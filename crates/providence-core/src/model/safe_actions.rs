//! Canonical authoring model for Rebuilt Enhanced timelines, persistent state
//! variables, and Safe Scenario Actions.
//!
//! Adapted from the owner's ConceptionRPG project (`iSynic/ConceptionRPG`) @ `f5052bed` (`crates/script/src/ast.rs`,
//! `notes/SCRIPT_LANGUAGE.md`) and aligned with Rebuilt `2ca83862`
//! (`src/scenarios/actions/`, `src/storage/packages/package_scenario_decoder.gd`).

use super::{ClassicAction, StableId};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum AuthoringTarget {
    #[default]
    ClassicCompatible,
    RebuiltEnhanced,
}

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum SafeActionVisibility {
    #[default]
    Public,
    Private,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeActionContext {
    Action,
    Encounter,
    Spell,
    Item,
    MonsterAi,
    Lifecycle,
    RuleModifier,
}

impl SafeActionContext {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Action => "action",
            Self::Encounter => "encounter",
            Self::Spell => "spell",
            Self::Item => "item",
            Self::MonsterAi => "monster-ai",
            Self::Lifecycle => "lifecycle",
            Self::RuleModifier => "rule-modifier",
        }
    }
}

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum SafeValueType {
    #[default]
    Void,
    Bool,
    Int,
    Float,
    String,
    ActorRef,
    EffectRef,
    CompanionRef,
    Coord,
    BoolArray,
    IntArray,
    FloatArray,
    StringArray,
    ActorRefArray,
    EffectRefArray,
    CompanionRefArray,
    CoordArray,
    LocationSnapshot,
    TimeSnapshot,
    WealthSnapshot,
    CharacterSnapshot,
    CharacterSnapshotArray,
    CombatSnapshot,
    ActionOutcome,
    EncounterOutcome,
    EffectOutcome,
    SpellValidationOutcome,
    SpellCastOutcome,
    SpellEffectOutcome,
    SpellTickOutcome,
    SpellExpirationOutcome,
    ItemOutcome,
    MonsterDecision,
    RuleModifier,
}

impl SafeValueType {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Void => "void",
            Self::Bool => "bool",
            Self::Int => "int",
            Self::Float => "float",
            Self::String => "string",
            Self::ActorRef => "actor-ref",
            Self::EffectRef => "effect-ref",
            Self::CompanionRef => "companion-ref",
            Self::Coord => "coord",
            Self::BoolArray => "bool-array",
            Self::IntArray => "int-array",
            Self::FloatArray => "float-array",
            Self::StringArray => "string-array",
            Self::ActorRefArray => "actor-ref-array",
            Self::EffectRefArray => "effect-ref-array",
            Self::CompanionRefArray => "companion-ref-array",
            Self::CoordArray => "coord-array",
            Self::LocationSnapshot => "location-snapshot",
            Self::TimeSnapshot => "time-snapshot",
            Self::WealthSnapshot => "wealth-snapshot",
            Self::CharacterSnapshot => "character-snapshot",
            Self::CharacterSnapshotArray => "character-snapshot-array",
            Self::CombatSnapshot => "combat-snapshot",
            Self::ActionOutcome => "action-outcome",
            Self::EncounterOutcome => "encounter-outcome",
            Self::EffectOutcome => "effect-outcome",
            Self::SpellValidationOutcome => "spell-validation-outcome",
            Self::SpellCastOutcome => "spell-cast-outcome",
            Self::SpellEffectOutcome => "spell-effect-outcome",
            Self::SpellTickOutcome => "spell-tick-outcome",
            Self::SpellExpirationOutcome => "spell-expiration-outcome",
            Self::ItemOutcome => "item-outcome",
            Self::MonsterDecision => "monster-decision",
            Self::RuleModifier => "rule-modifier",
        }
    }

    pub fn as_gdscript_name(self) -> &'static str {
        match self {
            Self::Void => "void",
            Self::Bool => "bool",
            Self::Int => "int",
            Self::Float => "float",
            Self::String => "String",
            Self::ActorRef => "Actor",
            Self::EffectRef => "EffectInstance",
            Self::CompanionRef => "Companion",
            Self::Coord => "Coord",
            Self::BoolArray => "Array[bool]",
            Self::IntArray => "Array[int]",
            Self::FloatArray => "Array[float]",
            Self::StringArray => "Array[String]",
            Self::ActorRefArray => "Array[Actor]",
            Self::EffectRefArray => "Array[EffectInstance]",
            Self::CompanionRefArray => "Array[Companion]",
            Self::CoordArray => "Array[Coord]",
            Self::CharacterSnapshotArray => "Array[Character]",
            Self::CharacterSnapshot => "Character",
            Self::LocationSnapshot => "Location",
            Self::TimeSnapshot => "Time",
            Self::WealthSnapshot => "Wealth",
            Self::CombatSnapshot => "Combat",
            Self::ActionOutcome => "ActionOutcome",
            Self::EncounterOutcome => "EncounterOutcome",
            Self::EffectOutcome => "EffectOutcome",
            Self::SpellValidationOutcome => "SpellValidationOutcome",
            Self::SpellCastOutcome => "SpellCastOutcome",
            Self::SpellEffectOutcome => "SpellEffectOutcome",
            Self::SpellTickOutcome => "SpellTickOutcome",
            Self::SpellExpirationOutcome => "SpellExpirationOutcome",
            Self::ItemOutcome => "ItemOutcome",
            Self::MonsterDecision => "MonsterDecision",
            Self::RuleModifier => "RuleModifier",
        }
    }

    pub fn from_gdscript_name(name: &str) -> Option<Self> {
        match name {
            "void" => Some(Self::Void),
            "bool" => Some(Self::Bool),
            "int" => Some(Self::Int),
            "float" => Some(Self::Float),
            "String" | "string" | "str" => Some(Self::String),
            "Actor" | "actor-ref" => Some(Self::ActorRef),
            "EffectInstance" | "effect-ref" => Some(Self::EffectRef),
            "Companion" | "companion-ref" => Some(Self::CompanionRef),
            "Coord" | "coord" => Some(Self::Coord),
            "Array[bool]" | "bool-array" => Some(Self::BoolArray),
            "Array[int]" | "int-array" => Some(Self::IntArray),
            "Array[float]" | "float-array" => Some(Self::FloatArray),
            "Array[String]" | "Array[str]" | "string-array" => Some(Self::StringArray),
            "Array[Actor]" | "actor-ref-array" => Some(Self::ActorRefArray),
            "Array[EffectInstance]" | "effect-ref-array" => Some(Self::EffectRefArray),
            "Array[Companion]" | "companion-ref-array" => Some(Self::CompanionRefArray),
            "Array[Coord]" | "coord-array" => Some(Self::CoordArray),
            "Character" | "character-snapshot" => Some(Self::CharacterSnapshot),
            "Array[Character]" | "character-snapshot-array" => Some(Self::CharacterSnapshotArray),
            "Location" | "location-snapshot" => Some(Self::LocationSnapshot),
            "Time" | "time-snapshot" => Some(Self::TimeSnapshot),
            "Wealth" | "wealth-snapshot" => Some(Self::WealthSnapshot),
            "Combat" | "combat-snapshot" => Some(Self::CombatSnapshot),
            "ActionOutcome" | "action-outcome" => Some(Self::ActionOutcome),
            "EncounterOutcome" | "encounter-outcome" => Some(Self::EncounterOutcome),
            "EffectOutcome" | "effect-outcome" => Some(Self::EffectOutcome),
            "SpellValidationOutcome" | "spell-validation-outcome" => {
                Some(Self::SpellValidationOutcome)
            }
            "SpellCastOutcome" | "spell-cast-outcome" => Some(Self::SpellCastOutcome),
            "SpellEffectOutcome" | "spell-effect-outcome" => Some(Self::SpellEffectOutcome),
            "SpellTickOutcome" | "spell-tick-outcome" => Some(Self::SpellTickOutcome),
            "SpellExpirationOutcome" | "spell-expiration-outcome" => {
                Some(Self::SpellExpirationOutcome)
            }
            "ItemOutcome" | "item-outcome" => Some(Self::ItemOutcome),
            "MonsterDecision" | "monster-decision" => Some(Self::MonsterDecision),
            "RuleModifier" | "rule-modifier" => Some(Self::RuleModifier),
            _ => None,
        }
    }
}

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum SafeStateScope {
    #[default]
    Campaign,
    Map,
    Party,
    Action,
}

impl SafeStateScope {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Campaign => "campaign",
            Self::Map => "map",
            Self::Party => "party",
            Self::Action => "action",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", content = "value", rename_all = "kebab-case")]
pub enum SafeLiteralValue {
    Null,
    Bool(bool),
    Int(i64),
    String(String),
}

impl SafeLiteralValue {
    pub fn to_json_value(&self) -> serde_json::Value {
        match self {
            Self::Null => serde_json::Value::Null,
            Self::Bool(value) => serde_json::Value::Bool(*value),
            Self::Int(value) => serde_json::Value::Number((*value).into()),
            Self::String(value) => serde_json::Value::String(value.clone()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeContentRefKind {
    Battle,
    Item,
    Treasure,
    Shop,
    Spell,
    Monster,
    Quest,
    Map,
    Message,
    StatusEffect,
}

impl SafeContentRefKind {
    pub fn domain_name(self) -> &'static str {
        match self {
            Self::Battle => "Battle",
            Self::Item => "Item",
            Self::Treasure => "Treasure",
            Self::Shop => "Shop",
            Self::Spell => "Spell",
            Self::Monster => "Monster",
            Self::Quest => "Quest",
            Self::Map => "Map",
            Self::Message => "Message",
            Self::StatusEffect => "StatusEffect",
        }
    }

    pub fn from_domain_name(name: &str) -> Option<Self> {
        match name {
            "Battle" => Some(Self::Battle),
            "Item" => Some(Self::Item),
            "Treasure" => Some(Self::Treasure),
            "Shop" => Some(Self::Shop),
            "Spell" => Some(Self::Spell),
            "Monster" => Some(Self::Monster),
            "Quest" => Some(Self::Quest),
            "Map" => Some(Self::Map),
            "Message" => Some(Self::Message),
            "StatusEffect" => Some(Self::StatusEffect),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SafeContentRef {
    pub kind: SafeContentRefKind,
    pub target: StableId,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeVarScope {
    Parameter,
    Local,
    Persistent,
    Context,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeUnaryOp {
    Not,
    Neg,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeBinaryOp {
    Eq,
    Ne,
    Lt,
    Le,
    Gt,
    Ge,
    Add,
    Sub,
    Mul,
    Div,
    And,
    Or,
}

impl SafeBinaryOp {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Eq => "==",
            Self::Ne => "!=",
            Self::Lt => "<",
            Self::Le => "<=",
            Self::Gt => ">",
            Self::Ge => ">=",
            Self::Add => "+",
            Self::Sub => "-",
            Self::Mul => "*",
            Self::Div => "/",
            Self::And => "and",
            Self::Or => "or",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeCollectionOp {
    Count,
    Any,
    All,
    First,
}

impl SafeCollectionOp {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Count => "count",
            Self::Any => "any",
            Self::All => "all",
            Self::First => "first",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "kebab-case")]
pub enum SafeExpr {
    Literal {
        value: SafeLiteralValue,
    },
    ContentRef {
        reference: SafeContentRef,
    },
    Variable {
        scope: SafeVarScope,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        state_scope: Option<SafeStateScope>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        owner_id: Option<StableId>,
        name: String,
    },
    Array {
        values: Vec<SafeExpr>,
    },
    Record {
        fields: BTreeMap<String, SafeExpr>,
    },
    Unary {
        operator: SafeUnaryOp,
        operand: Box<SafeExpr>,
    },
    Binary {
        operator: SafeBinaryOp,
        left: Box<SafeExpr>,
        right: Box<SafeExpr>,
    },
    Member {
        object: Box<SafeExpr>,
        member: String,
    },
    Collection {
        operation: SafeCollectionOp,
        collection: Box<SafeExpr>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        item_name: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        predicate: Option<Box<SafeExpr>>,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeAssignScope {
    Local,
    Persistent,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum SafeAssignOp {
    #[default]
    Set,
    AddAssign,
    SubAssign,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SafeElifBranch {
    pub condition: SafeExpr,
    pub body: Vec<SafeStmt>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SafeChoiceArm {
    pub label: String,
    pub body: Vec<SafeStmt>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SafeValueArm {
    pub value: SafeLiteralValue,
    pub body: Vec<SafeStmt>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "kebab-case")]
pub enum SafeStmt {
    Comment {
        text: String,
    },
    Let {
        name: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        value_type: Option<SafeValueType>,
        value: SafeExpr,
    },
    Assign {
        scope: SafeAssignScope,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        state_scope: Option<SafeStateScope>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        owner_id: Option<StableId>,
        name: String,
        #[serde(default)]
        operator: SafeAssignOp,
        value: SafeExpr,
    },
    If {
        condition: SafeExpr,
        then_body: Vec<SafeStmt>,
        #[serde(default)]
        elif_branches: Vec<SafeElifBranch>,
        #[serde(default)]
        else_body: Vec<SafeStmt>,
    },
    While {
        condition: SafeExpr,
        body: Vec<SafeStmt>,
    },
    ForEach {
        item_name: String,
        collection: SafeExpr,
        body: Vec<SafeStmt>,
    },
    MatchChoice {
        prompt: SafeExpr,
        arms: Vec<SafeChoiceArm>,
    },
    MatchValue {
        subject: SafeExpr,
        arms: Vec<SafeValueArm>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        default_body: Option<Vec<SafeStmt>>,
    },
    Operation {
        operation: String,
        #[serde(default)]
        arguments: BTreeMap<String, SafeExpr>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        result: Option<String>,
    },
    CallAction {
        action_id: StableId,
        #[serde(default)]
        arguments: BTreeMap<String, SafeExpr>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        result: Option<String>,
    },
    Return {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        value: Option<SafeExpr>,
    },
    Halt {
        outcome: SafeLiteralValue,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SafeActionParameter {
    pub name: String,
    pub value_type: SafeValueType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub max_length: Option<u16>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScenarioStateVariable {
    pub scope: SafeStateScope,
    pub name: String,
    pub value_type: SafeValueType,
    pub default_value: SafeLiteralValue,
    #[serde(default)]
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScenarioActionRecord {
    pub id: StableId,
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub visibility: SafeActionVisibility,
    #[serde(default = "default_category")]
    pub category: String,
    #[serde(default = "default_version")]
    pub abi_version: u32,
    #[serde(default = "default_version")]
    pub implementation_version: u32,
    #[serde(default = "default_version")]
    pub state_schema_version: u32,
    #[serde(default)]
    pub parameters: Vec<SafeActionParameter>,
    #[serde(default)]
    pub return_type: SafeValueType,
    #[serde(default = "default_allowed_contexts")]
    pub allowed_contexts: Vec<SafeActionContext>,
    #[serde(default)]
    pub body: Vec<SafeStmt>,
}

fn default_category() -> String {
    "story".into()
}

fn default_version() -> u32 {
    1
}

fn default_allowed_contexts() -> Vec<SafeActionContext> {
    vec![SafeActionContext::Action, SafeActionContext::Encounter]
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "kebab-case")]
pub enum EnhancedTimelineStep {
    Classic {
        action: ClassicAction,
    },
    CallScenarioAction {
        action_id: StableId,
        #[serde(default)]
        arguments: BTreeMap<String, SafeExpr>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        result: Option<String>,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EnhancedProgramTimeline {
    pub owner_id: StableId,
    #[serde(default)]
    pub steps: Vec<EnhancedTimelineStep>,
}

pub(super) fn normalize(
    actions: &mut [ScenarioActionRecord],
    state_variables: &mut [ScenarioStateVariable],
    timelines: &mut [EnhancedProgramTimeline],
) {
    actions.sort_by(|left, right| left.id.cmp(&right.id));
    for action in actions {
        action.allowed_contexts.sort();
        action.allowed_contexts.dedup();
    }
    state_variables.sort_by(|left, right| {
        (left.scope, left.name.as_str()).cmp(&(right.scope, right.name.as_str()))
    });
    timelines.sort_by(|left, right| left.owner_id.cmp(&right.owner_id));
}
