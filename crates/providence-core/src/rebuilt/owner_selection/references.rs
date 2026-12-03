use super::{
    RebuiltV3ReachableOwnerError, RebuiltV3RuntimeCatalogKind, RebuiltV3RuntimeCatalogReference,
};
use crate::{
    model::StableId,
    rebuilt::RebuiltV3ScenarioDocument,
    safe_script::{RebuiltSafeExpression, RebuiltSafeInstruction},
};
use std::collections::BTreeSet;

pub(super) fn derive_catalog_references(
    scenario: &RebuiltV3ScenarioDocument,
    allow_deferred: bool,
) -> Result<Vec<RebuiltV3RuntimeCatalogReference>, RebuiltV3ReachableOwnerError> {
    let mut references = BTreeSet::new();
    for program in &scenario.programs {
        for instruction in &program.instructions {
            if scenario.incomplete_extra_code_for(instruction).is_some()
                || (allow_deferred && unavailable_catalog_row(instruction))
            {
                continue;
            }
            collect_instruction(&program.id, instruction, &mut references)?;
        }
    }
    for action in &scenario.scenario_actions {
        collect_safe_action(action, &mut references);
    }
    Ok(references.into_iter().collect())
}

fn collect_safe_action(
    action: &crate::safe_script::RebuiltScenarioAction,
    references: &mut BTreeSet<RebuiltV3RuntimeCatalogReference>,
) {
    for (index, instruction) in action.program.instructions.iter().enumerate() {
        let RebuiltSafeInstruction::Operation {
            capability,
            arguments,
            ..
        } = instruction
        else {
            continue;
        };
        if capability == "core.economy.grant-treasure"
            && let Some(RebuiltSafeExpression::Literal {
                value: serde_json::Value::String(target),
            }) = arguments.get("treasureId")
            && let Some(native_id) = target
                .strip_prefix("classic.treasure.")
                .and_then(|raw| raw.parse::<i16>().ok())
        {
            add_reference(
                references,
                &action.id,
                10,
                format!("instructions[{index}].arguments.treasureId"),
                RebuiltV3RuntimeCatalogKind::Treasure,
                native_id,
            );
        }
        if capability == "core.service.open-shop"
            && let Some(RebuiltSafeExpression::Literal {
                value: serde_json::Value::String(target),
            }) = arguments.get("shopId")
            && let Some(native_id) = target
                .strip_prefix("classic.shop.")
                .and_then(|raw| raw.parse::<i16>().ok())
        {
            add_reference(
                references,
                &action.id,
                6,
                format!("instructions[{index}].arguments.shopId"),
                RebuiltV3RuntimeCatalogKind::Shop,
                native_id,
            );
        }
    }
}

fn collect_instruction(
    program: &StableId,
    instruction: &crate::rebuilt::RebuiltV3ClassicInstruction,
    references: &mut BTreeSet<RebuiltV3RuntimeCatalogReference>,
) -> Result<(), RebuiltV3ReachableOwnerError> {
    let action = format!("actions[{}]", instruction.slot);
    match instruction.opcode {
        6 => add_reference(
            references,
            program,
            6,
            format!("{action}.targetNativeId"),
            RebuiltV3RuntimeCatalogKind::Shop,
            instruction.id,
        ),
        10 => add_reference(
            references,
            program,
            10,
            format!("{action}.targetNativeId"),
            RebuiltV3RuntimeCatalogKind::Treasure,
            instruction.id,
        ),
        48 | 51 | 73 => {
            let extra_code = instruction
                .extra_code
                .as_deref()
                .filter(|values| values.len() >= 5)
                .ok_or_else(|| RebuiltV3ReachableOwnerError::MissingExtraCode {
                    program: program.clone(),
                    slot: instruction.slot,
                    opcode: instruction.opcode,
                    native_id: instruction.id,
                })?;
            let (kind, index, zero_is_sentinel) = match instruction.opcode {
                48 => (RebuiltV3RuntimeCatalogKind::Treasure, 4, true),
                51 | 73 => (RebuiltV3RuntimeCatalogKind::Shop, 0, false),
                _ => unreachable!(),
            };
            if !zero_is_sentinel || extra_code[index] != 0 {
                add_reference(
                    references,
                    program,
                    instruction.opcode,
                    format!("{action}.extraCode[{index}]"),
                    kind,
                    extra_code[index],
                );
            }
        }
        _ => {}
    }
    Ok(())
}

fn unavailable_catalog_row(instruction: &crate::rebuilt::RebuiltV3ClassicInstruction) -> bool {
    matches!(instruction.opcode, 48 | 51 | 73)
        && instruction
            .extra_code
            .as_ref()
            .is_none_or(|values| values.len() < 5)
}

fn add_reference(
    references: &mut BTreeSet<RebuiltV3RuntimeCatalogReference>,
    source: &StableId,
    runtime_opcode: i16,
    field_path: String,
    target_kind: RebuiltV3RuntimeCatalogKind,
    raw_native_id: i16,
) {
    references.insert(RebuiltV3RuntimeCatalogReference {
        source: source.clone(),
        runtime_opcode,
        field_path,
        target_kind,
        raw_native_id,
        target_native_id: i32::from(raw_native_id).unsigned_abs(),
    });
}
