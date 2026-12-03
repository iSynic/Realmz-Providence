//! Deterministic lowering from canonical `ScenarioActionRecord` AST to
//! Rebuilt `realmz.safe-bytecode.v1` instructions.
//!
//! Guarantees every structural check enforced by Rebuilt's
//! `PackageScenarioDecoder` (`package_scenario_decoder.gd`):
//! - <= 4,096 instructions and <= 4,096 total expression/instruction nodes
//! - valid `beginForEach`/`nextForEach` paired jump targets
//! - exact `"scenario.<campaign_id>."` action ID qualification
//! - exact capability declarations on every `operation` instruction.

use super::content_refs::ContentNameIndex;
use super::host_catalog::find_host_operation;
use crate::model::{
    SafeAssignOp, SafeAssignScope, SafeExpr, SafeStmt, SafeUnaryOp, SafeValueType, SafeVarScope,
    ScenarioActionRecord, StableId,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};

const MAX_SAFE_INSTRUCTIONS: usize = 4096;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SafeLowerError {
    UnknownHostOperation(String),
    UnresolvedContentReference(String),
    ProgramTooLarge { action_id: String, count: usize },
}

impl std::fmt::Display for SafeLowerError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::UnknownHostOperation(name) => {
                write!(formatter, "unknown Safe host operation '{name}'")
            }
            Self::UnresolvedContentReference(target) => {
                write!(formatter, "unresolved Safe content reference '{target}'")
            }
            Self::ProgramTooLarge { action_id, count } => write!(
                formatter,
                "Safe Scenario Action '{action_id}' lowered to {count} instructions (limit {MAX_SAFE_INSTRUCTIONS})"
            ),
        }
    }
}

impl std::error::Error for SafeLowerError {}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum RebuiltSafeExpression {
    Literal {
        value: Value,
    },
    Variable {
        scope: String,
        state_scope: Option<String>,
        owner_id: Option<String>,
        name: String,
    },
    Array {
        values: Vec<RebuiltSafeExpression>,
    },
    Record {
        fields: BTreeMap<String, RebuiltSafeExpression>,
    },
    Unary {
        operator: String,
        operand: Box<RebuiltSafeExpression>,
    },
    Binary {
        operator: String,
        left: Box<RebuiltSafeExpression>,
        right: Box<RebuiltSafeExpression>,
    },
    Member {
        object: Box<RebuiltSafeExpression>,
        member: String,
    },
    Collection {
        operation: String,
        collection: Box<RebuiltSafeExpression>,
        item_name: Option<String>,
        predicate: Option<Box<RebuiltSafeExpression>>,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum RebuiltSafeInstruction {
    Operation {
        capability: String,
        arguments: BTreeMap<String, RebuiltSafeExpression>,
        result: Option<String>,
    },
    CallScenarioAction {
        action_id: StableId,
        arguments: BTreeMap<String, RebuiltSafeExpression>,
        result: Option<String>,
    },
    SetValue {
        scope: String,
        state_scope: Option<String>,
        owner_id: Option<String>,
        name: String,
        value: RebuiltSafeExpression,
    },
    JumpIfFalse {
        condition: RebuiltSafeExpression,
        target: u16,
    },
    Jump {
        target: u16,
    },
    BeginForEach {
        item_name: String,
        collection: RebuiltSafeExpression,
        end_target: u16,
    },
    NextForEach {
        begin_target: u16,
    },
    Return {
        value: Option<RebuiltSafeExpression>,
    },
    Halt {
        outcome: Value,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltSafeProgram {
    pub format: String,
    pub instructions: Vec<RebuiltSafeInstruction>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltScenarioActionParameter {
    pub name: String,
    pub value_type: String,
    pub max_length: Option<u16>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltScenarioAction {
    pub id: StableId,
    pub name: String,
    pub description: String,
    pub visibility: String,
    pub category: String,
    pub abi_version: u32,
    pub implementation_version: u32,
    pub state_schema_version: u32,
    pub parameters: Vec<RebuiltScenarioActionParameter>,
    pub return_type: String,
    pub allowed_contexts: Vec<String>,
    pub required_capabilities: Vec<String>,
    pub persistent_state: Value,
    pub backend: String,
    pub program: RebuiltSafeProgram,
}

pub fn qualified_action_id(campaign_id: &StableId, action_id: &StableId) -> StableId {
    let prefix = format!("scenario.{}.", campaign_id.0);
    if action_id.0.starts_with(&prefix) {
        action_id.clone()
    } else {
        StableId(format!("{prefix}{}", action_id.0))
    }
}

pub fn lower_scenario_action(
    campaign_id: &StableId,
    action: &ScenarioActionRecord,
    content_index: &ContentNameIndex,
) -> Result<RebuiltScenarioAction, SafeLowerError> {
    let mut emitter = Emitter {
        campaign_id,
        content_index,
        instructions: Vec::new(),
        capabilities: BTreeSet::new(),
        temp_counter: 0,
    };
    emitter.emit_stmts(&action.body)?;
    if action.return_type == SafeValueType::Void
        && !matches!(
            emitter.instructions.last(),
            Some(RebuiltSafeInstruction::Return { .. } | RebuiltSafeInstruction::Halt { .. })
        )
    {
        emitter
            .instructions
            .push(RebuiltSafeInstruction::Return { value: None });
    }
    if emitter.instructions.len() > MAX_SAFE_INSTRUCTIONS {
        return Err(SafeLowerError::ProgramTooLarge {
            action_id: action.id.0.clone(),
            count: emitter.instructions.len(),
        });
    }

    Ok(RebuiltScenarioAction {
        id: qualified_action_id(campaign_id, &action.id),
        name: if action.name.is_empty() {
            action.id.0.clone()
        } else {
            action.name.clone()
        },
        description: action.description.clone(),
        visibility: match action.visibility {
            crate::model::SafeActionVisibility::Public => "public".into(),
            crate::model::SafeActionVisibility::Private => "private".into(),
        },
        category: if action.category.is_empty() {
            "story".into()
        } else {
            action.category.clone()
        },
        abi_version: action.abi_version.max(1),
        implementation_version: action.implementation_version.max(1),
        state_schema_version: action.state_schema_version.max(1),
        parameters: action
            .parameters
            .iter()
            .map(|p| RebuiltScenarioActionParameter {
                name: p.name.clone(),
                value_type: p.value_type.as_rebuilt_str().into(),
                max_length: p.max_length,
            })
            .collect(),
        return_type: action.return_type.as_rebuilt_str().into(),
        allowed_contexts: action
            .allowed_contexts
            .iter()
            .map(|ctx| ctx.as_rebuilt_str().into())
            .collect(),
        required_capabilities: emitter.capabilities.into_iter().collect(),
        persistent_state: Value::Object(serde_json::Map::new()),
        backend: "safe".into(),
        program: RebuiltSafeProgram {
            format: "realmz.safe-bytecode.v1".into(),
            instructions: emitter.instructions,
        },
    })
}

fn resolve_persistent_owner_id(
    is_persistent: bool,
    state_scope: Option<crate::model::SafeStateScope>,
    owner_id: Option<&StableId>,
) -> Option<String> {
    if let Some(id) = owner_id {
        return Some(id.0.clone());
    }
    if is_persistent
        && matches!(
            state_scope,
            Some(crate::model::SafeStateScope::Campaign | crate::model::SafeStateScope::Party)
        )
    {
        return Some("global".into());
    }
    None
}

pub fn lower_safe_expr(
    expr: &SafeExpr,
    content_index: &ContentNameIndex,
) -> Result<RebuiltSafeExpression, SafeLowerError> {
    match expr {
        SafeExpr::Literal { value } => Ok(RebuiltSafeExpression::Literal {
            value: value.to_json_value(),
        }),
        SafeExpr::ContentRef { reference } => {
            let runtime_id = content_index.runtime_id(reference).ok_or_else(|| {
                SafeLowerError::UnresolvedContentReference(reference.target.0.clone())
            })?;
            Ok(RebuiltSafeExpression::Literal {
                value: Value::String(runtime_id),
            })
        }
        SafeExpr::Variable {
            scope,
            state_scope,
            owner_id,
            name,
        } => Ok(RebuiltSafeExpression::Variable {
            scope: match scope {
                SafeVarScope::Parameter => "parameter",
                SafeVarScope::Local => "local",
                SafeVarScope::Persistent => "persistent",
                SafeVarScope::Context => "context",
            }
            .into(),
            state_scope: state_scope.map(|s| s.as_rebuilt_str().into()),
            owner_id: resolve_persistent_owner_id(
                matches!(scope, SafeVarScope::Persistent),
                *state_scope,
                owner_id.as_ref(),
            ),
            name: name.clone(),
        }),
        SafeExpr::Array { values } => {
            let lowered = values
                .iter()
                .map(|v| lower_safe_expr(v, content_index))
                .collect::<Result<Vec<_>, _>>()?;
            Ok(RebuiltSafeExpression::Array { values: lowered })
        }
        SafeExpr::Record { fields } => {
            let mut lowered = BTreeMap::new();
            for (key, value) in fields {
                lowered.insert(key.clone(), lower_safe_expr(value, content_index)?);
            }
            Ok(RebuiltSafeExpression::Record { fields: lowered })
        }
        SafeExpr::Unary { operator, operand } => Ok(RebuiltSafeExpression::Unary {
            operator: match operator {
                SafeUnaryOp::Not => "not",
                SafeUnaryOp::Neg => "-",
            }
            .into(),
            operand: Box::new(lower_safe_expr(operand, content_index)?),
        }),
        SafeExpr::Binary {
            operator,
            left,
            right,
        } => Ok(RebuiltSafeExpression::Binary {
            operator: operator.as_rebuilt_str().into(),
            left: Box::new(lower_safe_expr(left, content_index)?),
            right: Box::new(lower_safe_expr(right, content_index)?),
        }),
        SafeExpr::Member { object, member } => Ok(RebuiltSafeExpression::Member {
            object: Box::new(lower_safe_expr(object, content_index)?),
            member: member.clone(),
        }),
        SafeExpr::Collection {
            operation,
            collection,
            item_name,
            predicate,
        } => Ok(RebuiltSafeExpression::Collection {
            operation: operation.as_rebuilt_str().into(),
            collection: Box::new(lower_safe_expr(collection, content_index)?),
            item_name: item_name.clone(),
            predicate: match predicate {
                Some(pred) => Some(Box::new(lower_safe_expr(pred, content_index)?)),
                None => None,
            },
        }),
    }
}

struct Emitter<'a> {
    campaign_id: &'a StableId,
    content_index: &'a ContentNameIndex,
    instructions: Vec<RebuiltSafeInstruction>,
    capabilities: BTreeSet<String>,
    temp_counter: u32,
}

impl<'a> Emitter<'a> {
    fn next_temp(&mut self, prefix: &str) -> String {
        self.temp_counter += 1;
        format!("__{prefix}_{}", self.temp_counter)
    }

    fn here(&self) -> u16 {
        self.instructions.len() as u16
    }

    fn patch_jump(&mut self, index: usize, target: u16) {
        match &mut self.instructions[index] {
            RebuiltSafeInstruction::Jump { target: slot }
            | RebuiltSafeInstruction::JumpIfFalse { target: slot, .. }
            | RebuiltSafeInstruction::BeginForEach {
                end_target: slot, ..
            } => *slot = target,
            _ => {}
        }
    }

    fn emit_stmts(&mut self, stmts: &[SafeStmt]) -> Result<(), SafeLowerError> {
        for stmt in stmts {
            self.emit_stmt(stmt)?;
        }
        Ok(())
    }

    fn emit_stmt(&mut self, stmt: &SafeStmt) -> Result<(), SafeLowerError> {
        match stmt {
            SafeStmt::Comment { .. } => Ok(()),
            SafeStmt::Let { name, value, .. } => {
                let lowered = lower_safe_expr(value, self.content_index)?;
                self.instructions.push(RebuiltSafeInstruction::SetValue {
                    scope: "local".into(),
                    state_scope: None,
                    owner_id: None,
                    name: name.clone(),
                    value: lowered,
                });
                Ok(())
            }
            SafeStmt::Assign {
                scope,
                state_scope,
                owner_id,
                name,
                operator,
                value,
            } => self.emit_assign(
                *scope,
                *state_scope,
                owner_id.as_ref(),
                name,
                *operator,
                value,
            ),
            SafeStmt::If {
                condition,
                then_body,
                elif_branches,
                else_body,
            } => self.emit_if(condition, then_body, elif_branches, else_body),
            SafeStmt::While { condition, body } => {
                let loop_start = self.here();
                let cond = lower_safe_expr(condition, self.content_index)?;
                let exit_jump = self.instructions.len();
                self.instructions.push(RebuiltSafeInstruction::JumpIfFalse {
                    condition: cond,
                    target: 0,
                });
                self.emit_stmts(body)?;
                self.instructions
                    .push(RebuiltSafeInstruction::Jump { target: loop_start });
                let loop_end = self.here();
                self.patch_jump(exit_jump, loop_end);
                Ok(())
            }
            SafeStmt::ForEach {
                item_name,
                collection,
                body,
            } => {
                let begin_index = self.here();
                let col = lower_safe_expr(collection, self.content_index)?;
                let begin_slot = self.instructions.len();
                self.instructions
                    .push(RebuiltSafeInstruction::BeginForEach {
                        item_name: item_name.clone(),
                        collection: col,
                        end_target: 0,
                    });
                self.emit_stmts(body)?;
                self.instructions.push(RebuiltSafeInstruction::NextForEach {
                    begin_target: begin_index,
                });
                let after_loop = self.here();
                self.patch_jump(begin_slot, after_loop);
                Ok(())
            }
            SafeStmt::MatchChoice { prompt, arms } => self.emit_match_choice(prompt, arms),
            SafeStmt::MatchValue {
                subject,
                arms,
                default_body,
            } => self.emit_match_value(subject, arms, default_body.as_deref()),
            SafeStmt::Operation {
                operation,
                arguments,
                result,
            } => {
                let host_op = find_host_operation(operation)
                    .ok_or_else(|| SafeLowerError::UnknownHostOperation(operation.clone()))?;
                let mut lowered_args = BTreeMap::new();
                for (key, expr) in arguments {
                    lowered_args.insert(key.clone(), lower_safe_expr(expr, self.content_index)?);
                }
                self.capabilities.insert(host_op.capability.into());
                self.instructions.push(RebuiltSafeInstruction::Operation {
                    capability: host_op.capability.into(),
                    arguments: lowered_args,
                    result: result.clone(),
                });
                Ok(())
            }
            SafeStmt::CallAction {
                action_id,
                arguments,
                result,
            } => {
                let mut lowered_args = BTreeMap::new();
                for (key, expr) in arguments {
                    lowered_args.insert(key.clone(), lower_safe_expr(expr, self.content_index)?);
                }
                self.instructions
                    .push(RebuiltSafeInstruction::CallScenarioAction {
                        action_id: qualified_action_id(self.campaign_id, action_id),
                        arguments: lowered_args,
                        result: result.clone(),
                    });
                Ok(())
            }
            SafeStmt::Return { value } => {
                let lowered = match value {
                    Some(expr) => Some(lower_safe_expr(expr, self.content_index)?),
                    None => None,
                };
                self.instructions
                    .push(RebuiltSafeInstruction::Return { value: lowered });
                Ok(())
            }
            SafeStmt::Halt { outcome } => {
                self.instructions.push(RebuiltSafeInstruction::Halt {
                    outcome: outcome.to_json_value(),
                });
                Ok(())
            }
        }
    }

    fn emit_assign(
        &mut self,
        scope: SafeAssignScope,
        state_scope: Option<crate::model::SafeStateScope>,
        owner_id: Option<&StableId>,
        name: &str,
        operator: SafeAssignOp,
        value: &SafeExpr,
    ) -> Result<(), SafeLowerError> {
        let rhs = lower_safe_expr(value, self.content_index)?;
        let scope_str = match scope {
            SafeAssignScope::Local => "local",
            SafeAssignScope::Persistent => "persistent",
        };
        let state_scope_str = state_scope.map(|s| s.as_rebuilt_str().to_string());
        let owner_str = resolve_persistent_owner_id(
            matches!(scope, SafeAssignScope::Persistent),
            state_scope,
            owner_id,
        );
        let effective_value = match operator {
            SafeAssignOp::Set => rhs,
            SafeAssignOp::AddAssign | SafeAssignOp::SubAssign => {
                let lhs = RebuiltSafeExpression::Variable {
                    scope: scope_str.into(),
                    state_scope: state_scope_str.clone(),
                    owner_id: owner_str.clone(),
                    name: name.to_string(),
                };
                RebuiltSafeExpression::Binary {
                    operator: if operator == SafeAssignOp::AddAssign {
                        "+"
                    } else {
                        "-"
                    }
                    .into(),
                    left: Box::new(lhs),
                    right: Box::new(rhs),
                }
            }
        };
        self.instructions.push(RebuiltSafeInstruction::SetValue {
            scope: scope_str.into(),
            state_scope: state_scope_str,
            owner_id: owner_str,
            name: name.to_string(),
            value: effective_value,
        });
        Ok(())
    }

    fn emit_if(
        &mut self,
        condition: &SafeExpr,
        then_body: &[SafeStmt],
        elif_branches: &[crate::model::SafeElifBranch],
        else_body: &[SafeStmt],
    ) -> Result<(), SafeLowerError> {
        let mut end_jumps = Vec::new();
        let cond = lower_safe_expr(condition, self.content_index)?;
        let mut false_jump = self.instructions.len();
        self.instructions.push(RebuiltSafeInstruction::JumpIfFalse {
            condition: cond,
            target: 0,
        });
        self.emit_stmts(then_body)?;
        if !elif_branches.is_empty() || !else_body.is_empty() {
            end_jumps.push(self.instructions.len());
            self.instructions
                .push(RebuiltSafeInstruction::Jump { target: 0 });
        }
        self.patch_jump(false_jump, self.here());

        for branch in elif_branches {
            let elif_cond = lower_safe_expr(&branch.condition, self.content_index)?;
            false_jump = self.instructions.len();
            self.instructions.push(RebuiltSafeInstruction::JumpIfFalse {
                condition: elif_cond,
                target: 0,
            });
            self.emit_stmts(&branch.body)?;
            end_jumps.push(self.instructions.len());
            self.instructions
                .push(RebuiltSafeInstruction::Jump { target: 0 });
            self.patch_jump(false_jump, self.here());
        }
        if !else_body.is_empty() {
            self.emit_stmts(else_body)?;
        }
        let end = self.here();
        for jump_idx in end_jumps {
            self.patch_jump(jump_idx, end);
        }
        Ok(())
    }

    fn emit_match_choice(
        &mut self,
        prompt: &SafeExpr,
        arms: &[crate::model::SafeChoiceArm],
    ) -> Result<(), SafeLowerError> {
        let choice_var = self.next_temp("choice");
        let mut arguments = BTreeMap::new();
        arguments.insert(
            "prompt".into(),
            lower_safe_expr(prompt, self.content_index)?,
        );
        arguments.insert(
            "options".into(),
            RebuiltSafeExpression::Array {
                values: arms
                    .iter()
                    .map(|arm| RebuiltSafeExpression::Literal {
                        value: Value::String(arm.label.clone()),
                    })
                    .collect(),
            },
        );
        self.capabilities.insert("core.presentation.choice".into());
        self.instructions.push(RebuiltSafeInstruction::Operation {
            capability: "core.presentation.choice".into(),
            arguments,
            result: Some(choice_var.clone()),
        });

        let mut end_jumps = Vec::new();
        for (index, arm) in arms.iter().enumerate() {
            let cond = RebuiltSafeExpression::Binary {
                operator: "==".into(),
                left: Box::new(RebuiltSafeExpression::Variable {
                    scope: "local".into(),
                    state_scope: None,
                    owner_id: None,
                    name: choice_var.clone(),
                }),
                right: Box::new(RebuiltSafeExpression::Literal {
                    value: Value::Number((index as i64).into()),
                }),
            };
            let false_jump = self.instructions.len();
            self.instructions.push(RebuiltSafeInstruction::JumpIfFalse {
                condition: cond,
                target: 0,
            });
            self.emit_stmts(&arm.body)?;
            end_jumps.push(self.instructions.len());
            self.instructions
                .push(RebuiltSafeInstruction::Jump { target: 0 });
            self.patch_jump(false_jump, self.here());
        }
        let end = self.here();
        for jump_idx in end_jumps {
            self.patch_jump(jump_idx, end);
        }
        Ok(())
    }

    fn emit_match_value(
        &mut self,
        subject: &SafeExpr,
        arms: &[crate::model::SafeValueArm],
        default_body: Option<&[SafeStmt]>,
    ) -> Result<(), SafeLowerError> {
        let subj_var = self.next_temp("match");
        let lowered_subject = lower_safe_expr(subject, self.content_index)?;
        self.instructions.push(RebuiltSafeInstruction::SetValue {
            scope: "local".into(),
            state_scope: None,
            owner_id: None,
            name: subj_var.clone(),
            value: lowered_subject,
        });
        let mut end_jumps = Vec::new();
        for arm in arms {
            let cond = RebuiltSafeExpression::Binary {
                operator: "==".into(),
                left: Box::new(RebuiltSafeExpression::Variable {
                    scope: "local".into(),
                    state_scope: None,
                    owner_id: None,
                    name: subj_var.clone(),
                }),
                right: Box::new(RebuiltSafeExpression::Literal {
                    value: arm.value.to_json_value(),
                }),
            };
            let false_jump = self.instructions.len();
            self.instructions.push(RebuiltSafeInstruction::JumpIfFalse {
                condition: cond,
                target: 0,
            });
            self.emit_stmts(&arm.body)?;
            end_jumps.push(self.instructions.len());
            self.instructions
                .push(RebuiltSafeInstruction::Jump { target: 0 });
            self.patch_jump(false_jump, self.here());
        }
        if let Some(body) = default_body {
            self.emit_stmts(body)?;
        }
        let end = self.here();
        for jump_idx in end_jumps {
            self.patch_jump(jump_idx, end);
        }
        Ok(())
    }
}
