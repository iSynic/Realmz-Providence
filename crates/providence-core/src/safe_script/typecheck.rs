//! Static validation and capability inference for Safe Scenario Actions.

use super::content_refs::{ContentNameIndex, ContentRefResolution, closest_match};
use super::host_catalog::{
    HostEngineSupport, HostParamKind, YIELDING_CAPABILITIES, find_host_operation,
    find_host_operation_by_capability,
};
use super::parser::ScriptDiagnostic;
use crate::model::{
    MAX_STATUS_EFFECTS, ProjectSnapshot, STATUS_EFFECT_HOOK_KEYS, SafeActionContext,
    SafeAssignScope, SafeCollectionOp, SafeContentRef, SafeExpr, SafeStmt, SafeValueType,
    SafeVarScope, ScenarioActionRecord, StableId, qualified_status_effect_id, record_hook_contract,
};
use std::collections::{BTreeMap, BTreeSet};

const MAX_ARRAY_ITEMS: usize = 256;
const MAX_EXPR_DEPTH: usize = 64;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckedActionInfo {
    pub action_id: StableId,
    pub required_capabilities: Vec<String>,
    pub content_references: Vec<SafeContentRef>,
    pub called_actions: Vec<StableId>,
    pub yields: bool,
    pub yield_chain: Vec<String>,
}

fn direct_yield_step(required_capabilities: &[String]) -> Option<String> {
    required_capabilities
        .iter()
        .find(|cap| YIELDING_CAPABILITIES.contains(&cap.as_str()))
        .map(|cap| {
            find_host_operation_by_capability(cap)
                .map(|op| format!("{}()", op.name))
                .unwrap_or_else(|| cap.clone())
        })
}

pub fn validate_all_scenario_actions(
    snapshot: &ProjectSnapshot,
) -> Result<BTreeMap<StableId, CheckedActionInfo>, Vec<ScriptDiagnostic>> {
    let content_index = ContentNameIndex::from_snapshot(snapshot);
    let action_map: BTreeMap<&str, &ScenarioActionRecord> = snapshot
        .scenario_actions
        .iter()
        .map(|action| (action.id.0.as_str(), action))
        .collect();
    let state_names: BTreeSet<&str> = snapshot
        .state_definitions
        .iter()
        .map(|variable| variable.name.as_str())
        .collect();

    let mut errors = Vec::new();
    let mut infos = BTreeMap::new();
    for action in &snapshot.scenario_actions {
        let mut checker = ActionChecker {
            action,
            action_map: &action_map,
            content_index: &content_index,
            state_names: &state_names,
            locals: BTreeSet::new(),
            params: action.parameters.iter().map(|p| p.name.clone()).collect(),
            capabilities: BTreeSet::new(),
            content_refs: BTreeSet::new(),
            called_actions: BTreeSet::new(),
            errors: &mut errors,
        };
        checker.check_action();
        let required_capabilities: Vec<String> = checker.capabilities.into_iter().collect();
        let direct_step = direct_yield_step(&required_capabilities);
        let direct_yield = direct_step.is_some();
        infos.insert(
            action.id.clone(),
            CheckedActionInfo {
                action_id: action.id.clone(),
                required_capabilities,
                content_references: checker.content_refs.into_iter().collect(),
                called_actions: checker.called_actions.into_iter().collect(),
                yields: direct_yield,
                yield_chain: direct_step.into_iter().collect(),
            },
        );
    }

    propagate_transitive_yields(&mut infos);
    validate_instant_action_contexts(snapshot, &infos, &mut errors);
    validate_status_effects_and_hooks(snapshot, &action_map, &infos, &mut errors);

    if errors.is_empty() {
        Ok(infos)
    } else {
        Err(errors)
    }
}

/// Computes the map of yielding scenario action IDs to their shortest witness call chain
/// (e.g. `["_offer_surrender", "choose()"]`), independent of unrelated validation errors.
pub fn compute_yielding_scenario_action_chains(
    snapshot: &ProjectSnapshot,
) -> BTreeMap<StableId, Vec<String>> {
    let content_index = ContentNameIndex::from_snapshot(snapshot);
    let action_map: BTreeMap<&str, &ScenarioActionRecord> = snapshot
        .scenario_actions
        .iter()
        .map(|action| (action.id.0.as_str(), action))
        .collect();
    let state_names: BTreeSet<&str> = snapshot
        .state_definitions
        .iter()
        .map(|variable| variable.name.as_str())
        .collect();

    let mut scratch_errors = Vec::new();
    let mut infos = BTreeMap::new();
    for action in &snapshot.scenario_actions {
        let mut checker = ActionChecker {
            action,
            action_map: &action_map,
            content_index: &content_index,
            state_names: &state_names,
            locals: BTreeSet::new(),
            params: action.parameters.iter().map(|p| p.name.clone()).collect(),
            capabilities: BTreeSet::new(),
            content_refs: BTreeSet::new(),
            called_actions: BTreeSet::new(),
            errors: &mut scratch_errors,
        };
        checker.check_action();
        let required_capabilities: Vec<String> = checker.capabilities.into_iter().collect();
        let direct_step = direct_yield_step(&required_capabilities);
        let direct_yield = direct_step.is_some();
        infos.insert(
            action.id.clone(),
            CheckedActionInfo {
                action_id: action.id.clone(),
                required_capabilities,
                content_references: checker.content_refs.into_iter().collect(),
                called_actions: checker.called_actions.into_iter().collect(),
                yields: direct_yield,
                yield_chain: direct_step.into_iter().collect(),
            },
        );
    }

    propagate_transitive_yields(&mut infos);
    infos
        .into_iter()
        .filter(|(_, info)| info.yields)
        .map(|(id, info)| (id, info.yield_chain))
        .collect()
}

/// Computes the set of scenario action IDs that directly or transitively yield,
/// independent of hook-binding or unrelated script validation errors.
pub fn compute_yielding_scenario_actions(snapshot: &ProjectSnapshot) -> BTreeSet<StableId> {
    compute_yielding_scenario_action_chains(snapshot)
        .into_keys()
        .collect()
}

fn validate_instant_action_contexts(
    snapshot: &ProjectSnapshot,
    infos: &BTreeMap<StableId, CheckedActionInfo>,
    errors: &mut Vec<ScriptDiagnostic>,
) {
    for action in &snapshot.scenario_actions {
        let instant_only = !action.allowed_contexts.is_empty()
            && action.allowed_contexts.iter().all(|ctx| {
                matches!(
                    ctx,
                    SafeActionContext::RuleModifier | SafeActionContext::MonsterAi
                )
            });
        if !instant_only {
            continue;
        }
        if let Some(info) = infos.get(&action.id)
            && info.yields
        {
            let chain = if info.yield_chain.is_empty() {
                action.id.0.clone()
            } else {
                format!("{} -> {}", action.id.0, info.yield_chain.join(" -> "))
            };
            errors.push(ScriptDiagnostic {
                line: 1,
                column: 1,
                message: format!(
                    "[{}] Instant-only action '{}' cannot pause for player prompts (call chain: {chain}).",
                    action.id.0, action.id.0
                ),
                suggestion: Some(
                    "Remove blocking prompt/combat/time calls from this action or its helper calls."
                        .into(),
                ),
            });
        }
    }
}

/// Fixed-point closure mirroring Rebuilt `PackageHookValidator._compute_yielding_actions`.
fn propagate_transitive_yields(infos: &mut BTreeMap<StableId, CheckedActionInfo>) {
    loop {
        let yielding: BTreeMap<StableId, Vec<String>> = infos
            .iter()
            .filter(|(_, info)| info.yields)
            .map(|(id, info)| (id.clone(), info.yield_chain.clone()))
            .collect();
        let mut changed = false;
        for info in infos.values_mut() {
            if info.yields {
                continue;
            }
            if let Some(callee) = info
                .called_actions
                .iter()
                .find(|callee| yielding.contains_key(*callee))
            {
                let mut chain = vec![callee.0.clone()];
                if let Some(rest) = yielding.get(callee) {
                    chain.extend(rest.iter().cloned());
                }
                info.yields = true;
                info.yield_chain = chain;
                changed = true;
            }
        }
        if !changed {
            break;
        }
    }
}

fn validate_status_effects_and_hooks(
    snapshot: &ProjectSnapshot,
    action_map: &BTreeMap<&str, &ScenarioActionRecord>,
    infos: &BTreeMap<StableId, CheckedActionInfo>,
    errors: &mut Vec<ScriptDiagnostic>,
) {
    let push_err = |errors: &mut Vec<ScriptDiagnostic>, scope: &str, message: String| {
        errors.push(ScriptDiagnostic {
            line: 1,
            column: 1,
            message: format!("[{scope}] {message}"),
            suggestion: None,
        });
    };

    if snapshot.status_effects.len() > MAX_STATUS_EFFECTS {
        push_err(
            errors,
            "status-effects",
            format!(
                "Scenario defines {} StatusEffects (max {MAX_STATUS_EFFECTS}).",
                snapshot.status_effects.len()
            ),
        );
    }

    let spell_ids: BTreeSet<&str> = snapshot
        .standard_spells
        .iter()
        .chain(&snapshot.scenario_spells)
        .map(|s| s.definition.id.0.as_str())
        .collect();

    let mut seen_effects = BTreeSet::new();
    for effect in &snapshot.status_effects {
        let scope = format!("status-effect:{}", effect.id.0);
        let qualified = qualified_status_effect_id(&snapshot.project_id, &effect.id);
        for issue in effect.field_issues(&snapshot.project_id) {
            push_err(errors, &scope, issue.message);
        }
        if !seen_effects.insert(qualified.0.clone()) {
            push_err(
                errors,
                &scope,
                format!("Duplicate StatusEffect identity '{}'.", qualified.0),
            );
        }
        if let Some(overlay) = &effect.form_overlay {
            for granted_spell in &overlay.granted_spells {
                if !spell_ids.is_empty() && !spell_ids.contains(granted_spell.0.as_str()) {
                    push_err(
                        errors,
                        &scope,
                        format!("formOverlay grants missing spell '{}'.", granted_spell.0),
                    );
                }
            }
        }
        for (hook_key, action_id) in &effect.hooks {
            if !STATUS_EFFECT_HOOK_KEYS.contains(&hook_key.as_str()) {
                push_err(
                    errors,
                    &scope,
                    format!("Unknown StatusEffect hook '{hook_key}'."),
                );
                continue;
            }
            check_hook_binding(
                &scope,
                hook_key,
                action_id,
                SafeActionContext::RuleModifier,
                false,
                action_map,
                infos,
                errors,
            );
        }
    }

    for entry in &snapshot.record_script_hooks {
        let scope = format!("{}:{}", entry.owner_kind.as_str(), entry.owner_id.0);
        for (hook_key, action_id) in &entry.hooks {
            let Some((required_context, allows_yield)) =
                record_hook_contract(entry.owner_kind, hook_key)
            else {
                push_err(
                    errors,
                    &scope,
                    format!("Unknown {} hook '{hook_key}'.", entry.owner_kind.as_str()),
                );
                continue;
            };
            check_hook_binding(
                &scope,
                hook_key,
                action_id,
                required_context,
                allows_yield,
                action_map,
                infos,
                errors,
            );
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn check_hook_binding(
    scope: &str,
    hook_key: &str,
    action_id: &StableId,
    required_context: SafeActionContext,
    allows_yield: bool,
    action_map: &BTreeMap<&str, &ScenarioActionRecord>,
    infos: &BTreeMap<StableId, CheckedActionInfo>,
    errors: &mut Vec<ScriptDiagnostic>,
) {
    let Some(action) = action_map.get(action_id.0.as_str()) else {
        errors.push(ScriptDiagnostic {
            line: 1,
            column: 1,
            message: format!(
                "[{scope}] Hook '{hook_key}' references missing Scenario Action '{}'.",
                action_id.0
            ),
            suggestion: closest_match(&action_id.0, action_map.keys().copied()),
        });
        return;
    };
    if !action.allowed_contexts.contains(&required_context) {
        errors.push(ScriptDiagnostic {
            line: 1,
            column: 1,
            message: format!(
                "[{scope}] Hook '{hook_key}' references action '{}' which does not allow context '{}'.",
                action.id.0,
                required_context.as_rebuilt_str()
            ),
            suggestion: Some(format!("Add @context(\"{}\") to '{}'.", required_context.as_rebuilt_str(), action.id.0)),
        });
    }
    if !allows_yield
        && let Some(info) = infos.get(&action.id)
        && info.yields
    {
        let chain_suffix = if info.yield_chain.is_empty() {
            String::new()
        } else {
            format!(
                " (call chain: {hook_key} -> {} -> {})",
                action.id.0,
                info.yield_chain.join(" -> ")
            )
        };
        errors.push(ScriptDiagnostic {
            line: 1,
            column: 1,
            message: format!(
                "[{scope}] Synchronous hook '{hook_key}' cannot call yielding Scenario Action '{}'{chain_suffix}.",
                action.id.0
            ),
            suggestion: Some("Remove blocking UI/combat/time calls from this hook and its helper calls.".into()),
        });
    }
}

struct ActionChecker<'a> {
    action: &'a ScenarioActionRecord,
    action_map: &'a BTreeMap<&'a str, &'a ScenarioActionRecord>,
    content_index: &'a ContentNameIndex,
    state_names: &'a BTreeSet<&'a str>,
    locals: BTreeSet<String>,
    params: BTreeSet<String>,
    capabilities: BTreeSet<String>,
    content_refs: BTreeSet<SafeContentRef>,
    called_actions: BTreeSet<StableId>,
    errors: &'a mut Vec<ScriptDiagnostic>,
}

impl<'a> ActionChecker<'a> {
    fn error(&mut self, message: impl Into<String>, suggestion: Option<String>) {
        self.errors.push(ScriptDiagnostic {
            line: 1,
            column: 1,
            message: format!("[{}] {}", self.action.id.0, message.into()),
            suggestion,
        });
    }

    fn check_action(&mut self) {
        if self.action.id.0.is_empty() || self.action.id.0.starts_with("realmz.") {
            self.error(
                "Scenario Action ID cannot be empty or start with 'realmz.'.",
                None,
            );
        }
        if self.action.allowed_contexts.is_empty() {
            self.error(
                "Scenario Action must declare at least one allowed context.",
                None,
            );
        }
        if self.action.parameters.len() > MAX_ARRAY_ITEMS {
            self.error("Scenario Action exceeds 256 parameters.", None);
        }
        let mut seen_params = BTreeSet::new();
        for param in &self.action.parameters {
            if param.value_type == SafeValueType::Void {
                self.error(
                    format!("Parameter '{}' cannot have type void.", param.name),
                    None,
                );
            }
            if !seen_params.insert(param.name.as_str()) {
                self.error(format!("Duplicate parameter '{}'.", param.name), None);
            }
        }
        self.check_stmts(&self.action.body);
    }

    fn check_stmts(&mut self, stmts: &[SafeStmt]) {
        for stmt in stmts {
            self.check_stmt(stmt);
        }
    }

    fn check_stmt(&mut self, stmt: &SafeStmt) {
        match stmt {
            SafeStmt::Comment { .. } | SafeStmt::Halt { .. } => {}
            SafeStmt::Let { name, value, .. } => {
                self.check_expr(value, 0);
                self.locals.insert(name.clone());
            }
            SafeStmt::Assign {
                scope, name, value, ..
            } => {
                self.check_expr(value, 0);
                match scope {
                    SafeAssignScope::Local => {
                        if !self.locals.contains(name) {
                            self.error(format!("Assignment to undeclared local '{name}'."), None);
                        }
                    }
                    SafeAssignScope::Persistent => {
                        if !self.state_names.contains(name.as_str()) {
                            let hint = closest_match(name, self.state_names.iter().copied());
                            self.error(format!("Unknown persistent variable '{name}'."), hint);
                        }
                    }
                }
            }
            SafeStmt::If {
                condition,
                then_body,
                elif_branches,
                else_body,
            } => {
                self.check_expr(condition, 0);
                self.check_stmts(then_body);
                for branch in elif_branches {
                    self.check_expr(&branch.condition, 0);
                    self.check_stmts(&branch.body);
                }
                self.check_stmts(else_body);
            }
            SafeStmt::While { condition, body } => {
                self.check_expr(condition, 0);
                self.check_stmts(body);
            }
            SafeStmt::ForEach {
                item_name,
                collection,
                body,
            } => {
                self.check_expr(collection, 0);
                let had_local = self.locals.contains(item_name);
                self.locals.insert(item_name.clone());
                self.check_stmts(body);
                if !had_local {
                    self.locals.remove(item_name);
                }
            }
            SafeStmt::MatchChoice { prompt, arms } => {
                self.check_expr(prompt, 0);
                if arms.is_empty() || arms.len() > MAX_ARRAY_ITEMS {
                    self.error("match choose(...) requires between 1 and 256 arms.", None);
                }
                self.capabilities.insert("core.presentation.choice".into());
                for arm in arms {
                    self.check_stmts(&arm.body);
                }
            }
            SafeStmt::MatchValue {
                subject,
                arms,
                default_body,
            } => {
                self.check_expr(subject, 0);
                for arm in arms {
                    self.check_stmts(&arm.body);
                }
                if let Some(body) = default_body {
                    self.check_stmts(body);
                }
            }
            SafeStmt::Operation {
                operation,
                arguments,
                result,
            } => self.check_operation_stmt(operation, arguments, result.as_deref()),
            SafeStmt::CallAction {
                action_id,
                arguments,
                result,
            } => self.check_call_action_stmt(action_id, arguments, result.as_deref()),
            SafeStmt::Return { value } => {
                if let Some(expr) = value {
                    self.check_expr(expr, 0);
                    if self.action.return_type == SafeValueType::Void {
                        self.error("Void Scenario Action cannot return a value.", None);
                    }
                } else if self.action.return_type != SafeValueType::Void {
                    self.error("Non-void Scenario Action must return a value.", None);
                }
            }
        }
    }

    fn check_operation_stmt(
        &mut self,
        operation: &str,
        arguments: &BTreeMap<String, SafeExpr>,
        result: Option<&str>,
    ) {
        let Some(host_op) = find_host_operation(operation) else {
            let hint = closest_match(
                operation,
                super::host_catalog::HOST_OPERATIONS
                    .iter()
                    .map(|op| op.name),
            );
            self.error(format!("Unknown host operation '{operation}'."), hint);
            return;
        };
        if !matches!(
            host_op.support,
            HostEngineSupport::Shipped0_2
                | HostEngineSupport::Phase2Exploration
                | HostEngineSupport::Phase3DomainHooks
        ) {
            self.error(
                format!("Host operation '{operation}' requires a newer Rebuilt engine version."),
                None,
            );
        }
        for context in &self.action.allowed_contexts {
            if !host_op.contexts.contains(context) {
                self.error(
                    format!(
                        "Host operation '{operation}' is not allowed in '{}' context.",
                        context.as_rebuilt_str()
                    ),
                    None,
                );
            }
        }
        if result.is_some() && host_op.return_type == SafeValueType::Void {
            self.error(
                format!("Host operation '{operation}' returns void and cannot be assigned."),
                None,
            );
        }
        for param in host_op.params {
            match arguments.get(param.wire_name) {
                Some(expr) => {
                    self.check_expr(expr, 0);
                    if let HostParamKind::ContentRef(expected_kind) = param.kind
                        && let SafeExpr::ContentRef { reference } = expr
                        && reference.kind != expected_kind
                    {
                        self.error(
                            format!(
                                "Argument '{}' of '{operation}' expects {} reference.",
                                param.name,
                                expected_kind.domain_name()
                            ),
                            None,
                        );
                    }
                }
                None if !param.optional => {
                    self.error(
                        format!(
                            "Missing required argument '{}' for '{operation}'.",
                            param.name
                        ),
                        None,
                    );
                }
                None => {}
            }
        }
        self.capabilities.insert(host_op.capability.to_string());
        if let Some(target) = result {
            self.locals.insert(target.to_string());
        }
    }

    fn check_call_action_stmt(
        &mut self,
        action_id: &StableId,
        arguments: &BTreeMap<String, SafeExpr>,
        result: Option<&str>,
    ) {
        let Some(callee) = self.action_map.get(action_id.0.as_str()) else {
            let hint = closest_match(&action_id.0, self.action_map.keys().copied());
            self.error(format!("Unknown Scenario Action '{}'.", action_id.0), hint);
            return;
        };
        for context in &self.action.allowed_contexts {
            if !callee.allowed_contexts.contains(context) {
                self.error(
                    format!(
                        "Scenario Action '{}' is not allowed in '{}' context.",
                        callee.id.0,
                        context.as_rebuilt_str()
                    ),
                    None,
                );
            }
        }
        if arguments.len() != callee.parameters.len() {
            self.error(
                format!(
                    "Scenario Action '{}' expects {} argument(s), found {}.",
                    callee.id.0,
                    callee.parameters.len(),
                    arguments.len()
                ),
                None,
            );
        }
        for param in &callee.parameters {
            match arguments.get(&param.name) {
                Some(expr) => self.check_expr(expr, 0),
                None => self.error(
                    format!("Missing argument '{}' for '{}'.", param.name, callee.id.0),
                    None,
                ),
            }
        }
        if result.is_some() && callee.return_type == SafeValueType::Void {
            self.error(
                format!(
                    "Scenario Action '{}' returns void and cannot be assigned.",
                    callee.id.0
                ),
                None,
            );
        }
        self.called_actions.insert(callee.id.clone());
        if let Some(target) = result {
            self.locals.insert(target.to_string());
        }
    }

    fn check_expr(&mut self, expr: &SafeExpr, depth: usize) {
        if depth > MAX_EXPR_DEPTH {
            self.error("Expression exceeds maximum nesting depth (64).", None);
            return;
        }
        match expr {
            SafeExpr::Literal { .. } => {}
            SafeExpr::ContentRef { reference } => {
                if self.content_index.runtime_id(reference).is_none()
                    && !matches!(
                        self.content_index.resolve_by_id(reference.kind, 0),
                        ContentRefResolution::Resolved(_)
                    )
                {
                    self.error(
                        format!(
                            "Unresolved {} reference '{}'.",
                            reference.kind.domain_name(),
                            reference.target.0
                        ),
                        None,
                    );
                }
                self.content_refs.insert(reference.clone());
            }
            SafeExpr::Variable { scope, name, .. } => match scope {
                SafeVarScope::Local => {
                    if !self.locals.contains(name) {
                        self.error(format!("Undefined local variable '{name}'."), None);
                    }
                }
                SafeVarScope::Parameter => {
                    if !self.params.contains(name) {
                        self.error(format!("Undefined parameter '{name}'."), None);
                    }
                }
                SafeVarScope::Persistent => {
                    if !self.state_names.contains(name.as_str()) {
                        let hint = closest_match(name, self.state_names.iter().copied());
                        self.error(format!("Undefined persistent variable '{name}'."), hint);
                    }
                }
                SafeVarScope::Context => {}
            },
            SafeExpr::Array { values } => {
                if values.len() > MAX_ARRAY_ITEMS {
                    self.error("Array literal exceeds 256 elements.", None);
                }
                for child in values {
                    self.check_expr(child, depth + 1);
                }
            }
            SafeExpr::Record { fields } => {
                if fields.len() > MAX_ARRAY_ITEMS {
                    self.error("Record literal exceeds 256 fields.", None);
                }
                for child in fields.values() {
                    self.check_expr(child, depth + 1);
                }
            }
            SafeExpr::Unary { operand, .. } => self.check_expr(operand, depth + 1),
            SafeExpr::Binary { left, right, .. } => {
                self.check_expr(left, depth + 1);
                self.check_expr(right, depth + 1);
            }
            SafeExpr::Member { object, .. } => self.check_expr(object, depth + 1),
            SafeExpr::Collection {
                operation,
                collection,
                item_name,
                predicate,
            } => {
                self.check_expr(collection, depth + 1);
                let valid = match operation {
                    SafeCollectionOp::Count => item_name.is_none() && predicate.is_none(),
                    SafeCollectionOp::Any | SafeCollectionOp::All => {
                        item_name.is_some() && predicate.is_some()
                    }
                    SafeCollectionOp::First => item_name.is_some() == predicate.is_some(),
                };
                if !valid {
                    self.error(
                        format!(
                            "Collection operation '{}' has an invalid predicate shape.",
                            operation.as_rebuilt_str()
                        ),
                        None,
                    );
                }
                if let (Some(item), Some(pred)) = (item_name, predicate) {
                    let had = self.locals.contains(item);
                    self.locals.insert(item.clone());
                    self.check_expr(pred, depth + 1);
                    if !had {
                        self.locals.remove(item);
                    }
                }
            }
        }
    }
}
