use crate::model::{MapCoordinate, ProjectOrigin, ProjectSnapshot, StableId};
use crate::safe_script::{RebuiltSafeExpression, RebuiltScenarioAction};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3TriggerDestination {
    pub map_id: StableId,
    pub coordinate: MapCoordinate,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3Trigger {
    pub id: StableId,
    pub program_id: StableId,
    pub classic_record_index: u32,
    pub map_id: Option<StableId>,
    pub coordinate: Option<MapCoordinate>,
    pub active: bool,
    pub chance_percent: i8,
    pub post_action_location: Option<RebuiltV3TriggerDestination>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum RebuiltV3InstructionKind {
    ClassicAction,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum RebuiltV3ProgramOwnerKind {
    Trigger,
    ExtraActionPoint,
    SimpleEncounterResult,
    ComplexEncounterResult,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3ClassicInstruction {
    pub kind: RebuiltV3InstructionKind,
    pub slot: u8,
    pub raw_opcode: i16,
    pub opcode: i16,
    pub id: i16,
    pub gosub: bool,
    pub extra_code: Option<Vec<i16>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum RebuiltV3ProgramInstruction {
    Classic(RebuiltV3ClassicInstruction),
    CallScenarioAction(RebuiltV3CallScenarioActionInstruction),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3CallScenarioActionInstruction {
    pub kind: String,
    pub action_id: StableId,
    pub arguments: BTreeMap<String, RebuiltSafeExpression>,
    pub result: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3ScenarioProgram {
    pub id: StableId,
    pub owner_kind: RebuiltV3ProgramOwnerKind,
    pub owner_id: StableId,
    pub instructions: Vec<RebuiltV3ClassicInstruction>,
    #[serde(skip)]
    pub enhanced_instructions: Option<Vec<RebuiltV3ProgramInstruction>>,
}

impl RebuiltV3ScenarioProgram {
    pub fn has_safe_calls(&self) -> bool {
        self.enhanced_instructions.as_ref().is_some_and(|steps| {
            steps
                .iter()
                .any(|step| matches!(step, RebuiltV3ProgramInstruction::CallScenarioAction(_)))
        })
    }

    pub fn active_classic_instructions(&self) -> Vec<&RebuiltV3ClassicInstruction> {
        match &self.enhanced_instructions {
            Some(steps) => steps
                .iter()
                .filter_map(|step| match step {
                    RebuiltV3ProgramInstruction::Classic(classic) => Some(classic),
                    RebuiltV3ProgramInstruction::CallScenarioAction(_) => None,
                })
                .collect(),
            None => self.instructions.iter().collect(),
        }
    }
}

impl Serialize for RebuiltV3ScenarioProgram {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        use serde::ser::SerializeStruct;
        let mut state = serializer.serialize_struct("RebuiltV3ScenarioProgram", 4)?;
        state.serialize_field("id", &self.id)?;
        state.serialize_field("ownerKind", &self.owner_kind)?;
        state.serialize_field("ownerId", &self.owner_id)?;
        match &self.enhanced_instructions {
            Some(enhanced) => state.serialize_field("instructions", enhanced)?,
            None => state.serialize_field("instructions", &self.instructions)?,
        }
        state.end()
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3TriggerPrograms {
    pub triggers: Vec<RebuiltV3Trigger>,
    pub programs: Vec<RebuiltV3ScenarioProgram>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3ApplicationHooks {
    pub start_game: Option<StableId>,
    pub party_death: Option<StableId>,
    pub end_adventure: Option<StableId>,
    pub shop: Option<StableId>,
    pub temple: Option<StableId>,
}

pub type RebuiltV3ScenarioAction = RebuiltScenarioAction;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3StateDefinition {
    pub scope: String,
    pub name: String,
    pub value_type: String,
    pub default_value: Value,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RebuiltV3Migration {}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV3ScenarioDocument {
    pub kind: String,
    pub schema_version: u8,
    pub application_hooks: RebuiltV3ApplicationHooks,
    pub programs: Vec<RebuiltV3ScenarioProgram>,
    pub scenario_actions: Vec<RebuiltV3ScenarioAction>,
    pub state_definitions: Vec<RebuiltV3StateDefinition>,
    pub migrations: [RebuiltV3Migration; 0],
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub extra_code_tail: Option<RebuiltExtraCodeTail>,
}

impl RebuiltV3ScenarioDocument {
    pub fn has_safe_actions(&self) -> bool {
        !self.scenario_actions.is_empty()
            || !self.state_definitions.is_empty()
            || self.programs.iter().any(|program| {
                program.has_safe_calls()
                    || program
                        .enhanced_instructions
                        .as_ref()
                        .is_some_and(|steps| steps.len() > 8)
            })
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltExtraCodeTail {
    pub row_id: u64,
    pub available_bytes: u64,
}

impl RebuiltV3ScenarioDocument {
    pub fn incomplete_extra_code_for(
        &self,
        instruction: &RebuiltV3ClassicInstruction,
    ) -> Option<&RebuiltExtraCodeTail> {
        let tail = self.extra_code_tail.as_ref()?;
        // Castle 491816ad newland.c cases that call loadextracode(id).
        if ![
            -23, 2, 3, 7, 12, 13, 15, 16, 17, 18, 19, 20, 21, 22, 23, 30, 31, 33, 37, 38, 40, 41,
            42, 43, 45, 46, 48, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 63, 64, 65, 67, 68,
            69, 70, 72, 73, 74, 75, 76, 77, 78, 81, 85, 86, 87, 90, 92, 103, 106, 107, 108, 120,
            121, 122, 123, 124, 125, 126,
        ]
        .contains(&instruction.opcode)
        {
            return None;
        }
        let primary = u64::try_from(instruction.id).ok()?;
        (primary == tail.row_id || instruction.opcode == 92 && primary + 1 == tail.row_id)
            .then_some(tail)
    }
}

pub fn imported_extra_code_tail(snapshot: &ProjectSnapshot) -> Option<RebuiltExtraCodeTail> {
    if !matches!(snapshot.origin, ProjectOrigin::Imported { .. }) {
        return None;
    }
    let source = snapshot
        .classic_sources
        .iter()
        .find(|source| source.native_path == "Data EDCD")?;
    let record_bytes = crate::codecs::EXTRA_CODE_RECORD_BYTES as u64;
    let available_bytes = source.byte_length % record_bytes;
    // Classic encoding extends the complete body before reattaching source residue.
    let complete_rows = snapshot
        .extra_codes
        .iter()
        .map(|row| u64::from(row.native_id.0) + 1)
        .max()
        .unwrap_or(0)
        .max(source.byte_length / record_bytes);
    (available_bytes != 0).then_some(RebuiltExtraCodeTail {
        row_id: complete_rows,
        available_bytes,
    })
}
