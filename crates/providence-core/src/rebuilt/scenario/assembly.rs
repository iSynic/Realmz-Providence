use super::application_hooks::project_application_hooks;
use super::map_references::validate_program_context_and_map_references;
use super::random_rectangles::validate_random_rectangle_references;
use super::references::ProgramReferences;
use super::triggers::{
    project_rebuilt_v3_selected_trigger_programs, project_rebuilt_v3_trigger_programs,
};
use super::{
    RebuiltV3CallScenarioActionInstruction, RebuiltV3InstructionKind, RebuiltV3ProgramInstruction,
    RebuiltV3ProgramOwnerKind, RebuiltV3ScenarioDocument, RebuiltV3ScenarioError,
    RebuiltV3ScenarioProgram, RebuiltV3StateDefinition, imported_extra_code_tail,
};
use crate::model::{
    AuthoringTarget, EnhancedTimelineStep, ProjectSnapshot, SafeActionContext,
    SafeActionVisibility, ScenarioActionRecord, StableId,
};
use crate::rebuilt::runtime_ids::resolve_enhanced_timeline_program_id;
use crate::rebuilt::{
    RebuiltV3ComplexEncounterProjection, RebuiltV3ReachabilityReport,
    RebuiltV3SimpleEncounterProjection,
};
use crate::safe_script::{
    ContentNameIndex, lower_safe_expr, lower_scenario_action, qualified_action_id,
    validate_all_scenario_actions,
};
use std::collections::{BTreeMap, BTreeSet};

type ScenarioProjection = (
    RebuiltV3ScenarioDocument,
    RebuiltV3SimpleEncounterProjection,
    RebuiltV3ComplexEncounterProjection,
);

pub fn project_rebuilt_v3_scenario(
    snapshot: &ProjectSnapshot,
) -> Result<RebuiltV3ScenarioDocument, RebuiltV3ScenarioError> {
    project_rebuilt_v3_scenario_filtered(snapshot, None).map(|(document, _, _)| document)
}

struct ScenarioSelection {
    program_ids: BTreeSet<StableId>,
    simple_encounter_ids: BTreeSet<u32>,
    complex_encounter_ids: BTreeSet<u32>,
}

pub(crate) fn project_rebuilt_v3_selected_scenario(
    snapshot: &ProjectSnapshot,
    reachability: &RebuiltV3ReachabilityReport,
) -> Result<ScenarioProjection, RebuiltV3ScenarioError> {
    let selection = ScenarioSelection {
        program_ids: reachability.reachable_program_ids.iter().cloned().collect(),
        simple_encounter_ids: reachability
            .reachable_simple_encounter_ids
            .iter()
            .copied()
            .collect(),
        complex_encounter_ids: reachability
            .reachable_complex_encounter_ids
            .iter()
            .copied()
            .collect(),
    };
    project_rebuilt_v3_scenario_filtered(snapshot, Some(&selection))
}

fn project_rebuilt_v3_scenario_filtered(
    snapshot: &ProjectSnapshot,
    selection: Option<&ScenarioSelection>,
) -> Result<ScenarioProjection, RebuiltV3ScenarioError> {
    let contract = snapshot
        .scenario_application
        .as_ref()
        .ok_or(RebuiltV3ScenarioError::MissingApplicationContract)?;
    let (mut programs, simple, complex) = project_programs(snapshot, selection)?;
    let (scenario_actions, state_definitions) = project_safe_actions(snapshot, &mut programs)?;
    let program_ids = unique_program_ids(&programs)?;
    let timed = match selection {
        Some(_) => crate::rebuilt::encounters::project_rebuilt_v3_selected_timed_encounters(
            snapshot,
            &program_ids,
        ),
        None => crate::rebuilt::project_rebuilt_v3_timed_encounters(snapshot),
    }
    .map_err(|error| RebuiltV3ScenarioError::InvalidTimedEncounter(error.to_string()))?;
    let references = ProgramReferences::new(
        snapshot,
        &simple,
        &complex,
        program_ids,
        selection.is_some(),
    );
    references.validate(&programs)?;
    validate_timed_programs(&programs, timed.timed_encounters, references.allow_deferred)?;
    if !references.allow_deferred {
        validate_random_rectangle_references(snapshot, &references.program_ids)?;
    }
    validate_program_context_and_map_references(snapshot, &programs, references.allow_deferred)?;
    let application_hooks = project_application_hooks(
        snapshot,
        &contract.hooks,
        &references.program_ids,
        references.allow_deferred,
    )?;
    let document = RebuiltV3ScenarioDocument {
        kind: "realmz2.scenario".into(),
        schema_version: 3,
        application_hooks,
        programs,
        scenario_actions,
        state_definitions,
        migrations: [],
        extra_code_tail: imported_extra_code_tail(snapshot),
    };
    Ok((document, simple, complex))
}

fn project_safe_actions(
    snapshot: &ProjectSnapshot,
    programs: &mut [RebuiltV3ScenarioProgram],
) -> Result<
    (
        Vec<crate::safe_script::RebuiltScenarioAction>,
        Vec<RebuiltV3StateDefinition>,
    ),
    RebuiltV3ScenarioError,
> {
    if snapshot.scenario_actions.is_empty()
        && snapshot.state_definitions.is_empty()
        && snapshot.enhanced_timelines.is_empty()
        && snapshot.status_effects.is_empty()
        && snapshot.record_script_hooks.is_empty()
    {
        return Ok((Vec::new(), Vec::new()));
    }
    if snapshot.authoring_target != AuthoringTarget::RebuiltEnhanced {
        return Err(RebuiltV3ScenarioError::InvalidSafeAction(
            "Safe Scenario Actions and Enhanced timelines require Rebuilt Enhanced authoring target."
                .into(),
        ));
    }
    validate_all_scenario_actions(snapshot).map_err(|errors| {
        let summary = errors
            .into_iter()
            .map(|e| e.message)
            .collect::<Vec<_>>()
            .join("; ");
        RebuiltV3ScenarioError::InvalidSafeAction(summary)
    })?;
    let content_index = ContentNameIndex::from_snapshot(snapshot);
    let extra_codes = super::extra_code_index(&snapshot.extra_codes)?;
    let mut lowered_actions = Vec::with_capacity(snapshot.scenario_actions.len());
    for action in &snapshot.scenario_actions {
        lowered_actions.push(
            lower_scenario_action(&snapshot.project_id, action, &content_index)
                .map_err(|error| RebuiltV3ScenarioError::InvalidSafeAction(error.to_string()))?,
        );
    }
    let state_definitions = snapshot
        .state_definitions
        .iter()
        .map(|variable| RebuiltV3StateDefinition {
            scope: variable.scope.as_rebuilt_str().into(),
            name: variable.name.clone(),
            value_type: variable.value_type.as_rebuilt_str().into(),
            default_value: variable.default_value.to_json_value(),
            description: variable.description.clone(),
        })
        .collect();

    if !snapshot.enhanced_timelines.is_empty() {
        let action_map: BTreeMap<&str, &ScenarioActionRecord> = snapshot
            .scenario_actions
            .iter()
            .map(|action| (action.id.0.as_str(), action))
            .collect();
        let mut timeline_map: BTreeMap<StableId, &Vec<EnhancedTimelineStep>> = BTreeMap::new();
        for timeline in &snapshot.enhanced_timelines {
            let Some(program_id) =
                resolve_enhanced_timeline_program_id(snapshot, &timeline.owner_id)
            else {
                return Err(RebuiltV3ScenarioError::InvalidSafeAction(format!(
                    "Enhanced timeline '{}' does not identify a valid Action Point, Extra Action Point, or Encounter result.",
                    timeline.owner_id.0
                )));
            };
            if timeline_map
                .insert(program_id.clone(), &timeline.steps)
                .is_some()
            {
                return Err(RebuiltV3ScenarioError::InvalidSafeAction(format!(
                    "Duplicate Enhanced timeline targeting compiled program '{}'.",
                    program_id.0
                )));
            }
        }
        for program in programs.iter_mut() {
            let Some(steps) = timeline_map.get(&program.id) else {
                continue;
            };
            if steps.len() > 4096 {
                return Err(RebuiltV3ScenarioError::InvalidSafeAction(format!(
                    "Enhanced timeline '{}' exceeds 4,096 instructions.",
                    program.id.0
                )));
            }
            let required_context = match program.owner_kind {
                RebuiltV3ProgramOwnerKind::Trigger
                | RebuiltV3ProgramOwnerKind::ExtraActionPoint => SafeActionContext::Action,
                RebuiltV3ProgramOwnerKind::SimpleEncounterResult
                | RebuiltV3ProgramOwnerKind::ComplexEncounterResult => SafeActionContext::Encounter,
            };
            let mut projected = Vec::with_capacity(steps.len());
            for step in *steps {
                match step {
                    EnhancedTimelineStep::Classic { action } => {
                        let native_id = u32::try_from(action.target_native_id).ok();
                        let extra_code = native_id
                            .and_then(|id| extra_codes.get(&id))
                            .map(|values| values.to_vec());
                        projected.push(RebuiltV3ProgramInstruction::Classic(
                            super::RebuiltV3ClassicInstruction {
                                kind: RebuiltV3InstructionKind::ClassicAction,
                                slot: action.slot,
                                raw_opcode: action.raw_opcode,
                                opcode: action.opcode(),
                                id: action.target_native_id,
                                gosub: action.gosub(),
                                extra_code,
                            },
                        ));
                    }
                    EnhancedTimelineStep::CallScenarioAction {
                        action_id,
                        arguments,
                        result,
                    } => {
                        let Some(target) = action_map.get(action_id.0.as_str()) else {
                            return Err(RebuiltV3ScenarioError::InvalidSafeAction(format!(
                                "Enhanced timeline '{}' calls missing Scenario Action '{}'.",
                                program.id.0, action_id.0
                            )));
                        };
                        if target.visibility != SafeActionVisibility::Public {
                            return Err(RebuiltV3ScenarioError::InvalidSafeAction(format!(
                                "Enhanced timeline '{}' cannot call private helper '{}' directly.",
                                program.id.0, action_id.0
                            )));
                        }
                        if !target.allowed_contexts.contains(&required_context) {
                            return Err(RebuiltV3ScenarioError::InvalidSafeAction(format!(
                                "Scenario Action '{}' is not allowed in {} context '{}'.",
                                action_id.0,
                                required_context.as_rebuilt_str(),
                                program.id.0
                            )));
                        }
                        let mut lowered_args = BTreeMap::new();
                        for (key, expr) in arguments {
                            lowered_args.insert(
                                key.clone(),
                                lower_safe_expr(expr, &content_index).map_err(|error| {
                                    RebuiltV3ScenarioError::InvalidSafeAction(error.to_string())
                                })?,
                            );
                        }
                        projected.push(RebuiltV3ProgramInstruction::CallScenarioAction(
                            RebuiltV3CallScenarioActionInstruction {
                                kind: "callScenarioAction".into(),
                                action_id: qualified_action_id(&snapshot.project_id, action_id),
                                arguments: lowered_args,
                                result: result.clone(),
                            },
                        ));
                    }
                }
            }
            program.enhanced_instructions = Some(projected);
        }
    }

    Ok((lowered_actions, state_definitions))
}

fn project_programs(
    snapshot: &ProjectSnapshot,
    selection: Option<&ScenarioSelection>,
) -> Result<
    (
        Vec<RebuiltV3ScenarioProgram>,
        RebuiltV3SimpleEncounterProjection,
        RebuiltV3ComplexEncounterProjection,
    ),
    RebuiltV3ScenarioError,
> {
    // Failure order is trigger projection, Simple encounters, then Complex encounters.
    let trigger = match selection {
        Some(selection) => {
            project_rebuilt_v3_selected_trigger_programs(snapshot, &selection.program_ids)?
        }
        None => project_rebuilt_v3_trigger_programs(snapshot)?,
    };
    let simple = match selection {
        Some(selection) => {
            crate::rebuilt::encounters::project_rebuilt_v3_selected_simple_encounters(
                snapshot,
                &selection.simple_encounter_ids,
                &selection.program_ids,
            )?
        }
        None => crate::rebuilt::project_rebuilt_v3_simple_encounters(snapshot)?,
    };
    let complex = match selection {
        Some(selection) => {
            crate::rebuilt::encounters::project_rebuilt_v3_selected_complex_encounters(
                snapshot,
                &selection.complex_encounter_ids,
                &selection.program_ids,
            )?
        }
        None => crate::rebuilt::project_rebuilt_v3_complex_encounters(snapshot)?,
    };
    let mut programs = trigger.programs;
    programs.extend(simple.programs.iter().cloned());
    programs.extend(complex.programs.iter().cloned());
    programs.sort_by_key(|program| program.id.clone());
    Ok((programs, simple, complex))
}

fn unique_program_ids(
    programs: &[RebuiltV3ScenarioProgram],
) -> Result<BTreeSet<StableId>, RebuiltV3ScenarioError> {
    let mut ids = BTreeSet::new();
    for program in programs {
        if !ids.insert(program.id.clone()) {
            return Err(RebuiltV3ScenarioError::DuplicateProgramId(
                program.id.clone(),
            ));
        }
    }
    Ok(ids)
}

fn validate_timed_programs(
    programs: &[RebuiltV3ScenarioProgram],
    encounters: Vec<crate::rebuilt::RebuiltV3TimedEncounter>,
    allow_deferred: bool,
) -> Result<(), RebuiltV3ScenarioError> {
    for encounter in encounters {
        let valid_owner = programs.iter().any(|program| {
            program.id == encounter.program_id
                && program.owner_kind == RebuiltV3ProgramOwnerKind::ExtraActionPoint
        });
        if !valid_owner && !allow_deferred {
            return Err(RebuiltV3ScenarioError::InvalidTimedEncounterProgram {
                encounter_id: encounter.id,
                program: encounter.program_id,
            });
        }
    }
    Ok(())
}
