//! Canonical GDScript-style formatter for Safe Scenario Actions.
//!
//! Renders `ScenarioActionRecord` and `ScenarioStateVariable` back into clean
//! GDScript-style source that round-trips 1:1 through `parser.rs`, keeping the
//! Visual Outline and Code View synchronized over one canonical AST.

use super::content_refs::ContentNameIndex;
use super::host_catalog::find_host_operation;
use crate::model::{
    SafeActionContext, SafeAssignOp, SafeBinaryOp, SafeExpr, SafeLiteralValue, SafeStateScope,
    SafeStmt, SafeUnaryOp, SafeVarScope, ScenarioActionRecord, ScenarioStateVariable,
};
use std::collections::BTreeMap;

pub fn format_script_module(
    state_variables: &[ScenarioStateVariable],
    actions: &[ScenarioActionRecord],
    content_index: &ContentNameIndex,
) -> String {
    let mut out = String::new();
    for variable in state_variables {
        format_state_variable(variable, &mut out);
        out.push('\n');
    }
    if !state_variables.is_empty() && !actions.is_empty() {
        out.push('\n');
    }
    let action_params: BTreeMap<&str, Vec<&str>> = actions
        .iter()
        .map(|action| {
            (
                action.id.0.as_str(),
                action.parameters.iter().map(|p| p.name.as_str()).collect(),
            )
        })
        .collect();
    for (index, action) in actions.iter().enumerate() {
        if index > 0 {
            out.push('\n');
        }
        format_action(action, content_index, &action_params, &mut out);
    }
    out
}

pub fn format_single_action(
    action: &ScenarioActionRecord,
    state_variables: &[ScenarioStateVariable],
    all_actions: &[ScenarioActionRecord],
    content_index: &ContentNameIndex,
) -> String {
    let mut out = String::new();
    for variable in state_variables {
        format_state_variable(variable, &mut out);
        out.push('\n');
    }
    if !state_variables.is_empty() {
        out.push('\n');
    }
    let action_params: BTreeMap<&str, Vec<&str>> = all_actions
        .iter()
        .map(|item| {
            (
                item.id.0.as_str(),
                item.parameters.iter().map(|p| p.name.as_str()).collect(),
            )
        })
        .collect();
    format_action(action, content_index, &action_params, &mut out);
    out
}

fn format_state_variable(variable: &ScenarioStateVariable, out: &mut String) {
    match variable.scope {
        SafeStateScope::Campaign => out.push_str("@persistent var "),
        other => {
            out.push_str("@persistent(\"");
            out.push_str(other.as_rebuilt_str());
            out.push_str("\") var ");
        }
    }
    out.push_str(&variable.name);
    out.push_str(": ");
    out.push_str(variable.value_type.as_gdscript_name());
    out.push_str(" = ");
    out.push_str(&format_literal(&variable.default_value));
}

fn format_action(
    action: &ScenarioActionRecord,
    content_index: &ContentNameIndex,
    action_params: &BTreeMap<&str, Vec<&str>>,
    out: &mut String,
) {
    let default_contexts = [SafeActionContext::Action, SafeActionContext::Encounter];
    if action.allowed_contexts.as_slice() != default_contexts && !action.allowed_contexts.is_empty()
    {
        out.push_str("@context(");
        for (index, ctx) in action.allowed_contexts.iter().enumerate() {
            if index > 0 {
                out.push_str(", ");
            }
            out.push_str(&quote_string(ctx.as_rebuilt_str()));
        }
        out.push_str(")\n");
    }
    out.push_str("func ");
    out.push_str(&action.id.0);
    out.push('(');
    for (index, param) in action.parameters.iter().enumerate() {
        if index > 0 {
            out.push_str(", ");
        }
        out.push_str(&param.name);
        out.push_str(": ");
        out.push_str(param.value_type.as_gdscript_name());
    }
    out.push_str(") -> ");
    out.push_str(action.return_type.as_gdscript_name());
    out.push_str(":\n");
    format_block(&action.body, 1, content_index, action_params, out);
}

fn format_block(
    stmts: &[SafeStmt],
    indent: usize,
    content_index: &ContentNameIndex,
    action_params: &BTreeMap<&str, Vec<&str>>,
    out: &mut String,
) {
    if stmts.is_empty() {
        push_indent(out, indent);
        out.push_str("pass\n");
        return;
    }
    for stmt in stmts {
        format_stmt(stmt, indent, content_index, action_params, out);
    }
}

fn format_stmt(
    stmt: &SafeStmt,
    indent: usize,
    content_index: &ContentNameIndex,
    action_params: &BTreeMap<&str, Vec<&str>>,
    out: &mut String,
) {
    push_indent(out, indent);
    match stmt {
        SafeStmt::Comment { text } => {
            out.push_str("# ");
            out.push_str(text);
            out.push('\n');
        }
        SafeStmt::Let {
            name,
            value_type,
            value,
        } => {
            out.push_str("var ");
            out.push_str(name);
            if let Some(ty) = value_type {
                out.push_str(": ");
                out.push_str(ty.as_gdscript_name());
            }
            out.push_str(" = ");
            out.push_str(&format_expr(value, content_index));
            out.push('\n');
        }
        SafeStmt::Assign {
            name,
            operator,
            value,
            ..
        } => {
            out.push_str(name);
            let op_str = match operator {
                SafeAssignOp::Set => " = ",
                SafeAssignOp::AddAssign => " += ",
                SafeAssignOp::SubAssign => " -= ",
            };
            out.push_str(op_str);
            out.push_str(&format_expr(value, content_index));
            out.push('\n');
        }
        SafeStmt::If {
            condition,
            then_body,
            elif_branches,
            else_body,
        } => {
            out.push_str("if ");
            out.push_str(&format_expr(condition, content_index));
            out.push_str(":\n");
            format_block(then_body, indent + 1, content_index, action_params, out);
            for branch in elif_branches {
                push_indent(out, indent);
                out.push_str("elif ");
                out.push_str(&format_expr(&branch.condition, content_index));
                out.push_str(":\n");
                format_block(&branch.body, indent + 1, content_index, action_params, out);
            }
            if !else_body.is_empty() {
                push_indent(out, indent);
                out.push_str("else:\n");
                format_block(else_body, indent + 1, content_index, action_params, out);
            }
        }
        SafeStmt::While { condition, body } => {
            out.push_str("while ");
            out.push_str(&format_expr(condition, content_index));
            out.push_str(":\n");
            format_block(body, indent + 1, content_index, action_params, out);
        }
        SafeStmt::ForEach {
            item_name,
            collection,
            body,
        } => {
            out.push_str("for ");
            out.push_str(item_name);
            out.push_str(" in ");
            out.push_str(&format_expr(collection, content_index));
            out.push_str(":\n");
            format_block(body, indent + 1, content_index, action_params, out);
        }
        SafeStmt::MatchChoice { prompt, arms } => {
            out.push_str("match choose(");
            out.push_str(&format_expr(prompt, content_index));
            out.push_str(", [");
            for (index, arm) in arms.iter().enumerate() {
                if index > 0 {
                    out.push_str(", ");
                }
                out.push_str(&quote_string(&arm.label));
            }
            out.push_str("]):\n");
            for arm in arms {
                push_indent(out, indent + 1);
                out.push_str(&quote_string(&arm.label));
                out.push_str(":\n");
                format_block(&arm.body, indent + 2, content_index, action_params, out);
            }
        }
        SafeStmt::MatchValue {
            subject,
            arms,
            default_body,
        } => {
            out.push_str("match ");
            out.push_str(&format_expr(subject, content_index));
            out.push_str(":\n");
            for arm in arms {
                push_indent(out, indent + 1);
                out.push_str(&format_literal(&arm.value));
                out.push_str(":\n");
                format_block(&arm.body, indent + 2, content_index, action_params, out);
            }
            if let Some(body) = default_body {
                push_indent(out, indent + 1);
                out.push_str("_:\n");
                format_block(body, indent + 2, content_index, action_params, out);
            }
        }
        SafeStmt::Operation {
            operation,
            arguments,
            result,
        } => {
            if let Some(target) = result {
                out.push_str("var ");
                out.push_str(target);
                out.push_str(" = ");
            }
            out.push_str(operation);
            out.push('(');
            format_host_call_args(operation, arguments, content_index, out);
            out.push_str(")\n");
        }
        SafeStmt::CallAction {
            action_id,
            arguments,
            result,
        } => {
            if let Some(target) = result {
                out.push_str("var ");
                out.push_str(target);
                out.push_str(" = ");
            }
            out.push_str(&action_id.0);
            out.push('(');
            let ordered_names = action_params.get(action_id.0.as_str());
            if let Some(names) = ordered_names {
                for (index, name) in names.iter().enumerate() {
                    if index > 0 {
                        out.push_str(", ");
                    }
                    if let Some(expr) = arguments.get(*name) {
                        out.push_str(&format_expr(expr, content_index));
                    }
                }
            } else {
                for (index, expr) in arguments.values().enumerate() {
                    if index > 0 {
                        out.push_str(", ");
                    }
                    out.push_str(&format_expr(expr, content_index));
                }
            }
            out.push_str(")\n");
        }
        SafeStmt::Return { value } => {
            out.push_str("return");
            if let Some(expr) = value {
                out.push(' ');
                out.push_str(&format_expr(expr, content_index));
            }
            out.push('\n');
        }
        SafeStmt::Halt { outcome } => {
            out.push_str("halt ");
            out.push_str(&format_literal(outcome));
            out.push('\n');
        }
    }
}

fn format_host_call_args(
    operation: &str,
    arguments: &BTreeMap<String, SafeExpr>,
    content_index: &ContentNameIndex,
    out: &mut String,
) {
    if let Some(host_op) = find_host_operation(operation) {
        let mut first = true;
        for param in host_op.params {
            if let Some(expr) = arguments.get(param.wire_name) {
                if !first {
                    out.push_str(", ");
                }
                first = false;
                out.push_str(&format_expr(expr, content_index));
            }
        }
    } else {
        for (index, expr) in arguments.values().enumerate() {
            if index > 0 {
                out.push_str(", ");
            }
            out.push_str(&format_expr(expr, content_index));
        }
    }
}

pub fn format_expr(expr: &SafeExpr, content_index: &ContentNameIndex) -> String {
    match expr {
        SafeExpr::Literal { value } => format_literal(value),
        SafeExpr::ContentRef { reference } => content_index.format_reference(reference),
        SafeExpr::Variable { scope, name, .. } => match scope {
            SafeVarScope::Context => format!("ctx.{name}"),
            _ => name.clone(),
        },
        SafeExpr::Array { values } => {
            let items = values
                .iter()
                .map(|v| format_expr(v, content_index))
                .collect::<Vec<_>>()
                .join(", ");
            format!("[{items}]")
        }
        SafeExpr::Record { fields } => {
            let entries = fields
                .iter()
                .map(|(k, v)| format!("{}: {}", quote_string(k), format_expr(v, content_index)))
                .collect::<Vec<_>>()
                .join(", ");
            format!("{{{entries}}}")
        }
        SafeExpr::Unary { operator, operand } => match operator {
            SafeUnaryOp::Not => format!("not {}", format_expr(operand, content_index)),
            SafeUnaryOp::Neg => format!("-{}", format_expr(operand, content_index)),
        },
        SafeExpr::Binary {
            operator,
            left,
            right,
        } => {
            let op = match operator {
                SafeBinaryOp::Eq => "==",
                SafeBinaryOp::Ne => "!=",
                SafeBinaryOp::Lt => "<",
                SafeBinaryOp::Le => "<=",
                SafeBinaryOp::Gt => ">",
                SafeBinaryOp::Ge => ">=",
                SafeBinaryOp::Add => "+",
                SafeBinaryOp::Sub => "-",
                SafeBinaryOp::Mul => "*",
                SafeBinaryOp::Div => "/",
                SafeBinaryOp::And => "and",
                SafeBinaryOp::Or => "or",
            };
            format!(
                "{} {op} {}",
                format_expr(left, content_index),
                format_expr(right, content_index)
            )
        }
        SafeExpr::Member { object, member } => {
            format!("{}.{member}", format_expr(object, content_index))
        }
        SafeExpr::Collection {
            operation,
            collection,
            item_name,
            predicate,
        } => {
            let col = format_expr(collection, content_index);
            if let (Some(item), Some(pred)) = (item_name, predicate) {
                format!(
                    "{}({col}, {item} -> {})",
                    operation.as_rebuilt_str(),
                    format_expr(pred, content_index)
                )
            } else {
                format!("{}({col})", operation.as_rebuilt_str())
            }
        }
    }
}

fn format_literal(value: &SafeLiteralValue) -> String {
    match value {
        SafeLiteralValue::Null => "null".into(),
        SafeLiteralValue::Bool(true) => "true".into(),
        SafeLiteralValue::Bool(false) => "false".into(),
        SafeLiteralValue::Int(v) => v.to_string(),
        SafeLiteralValue::String(s) => quote_string(s),
    }
}

fn quote_string(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len() + 2);
    out.push('"');
    for ch in raw.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\t' => out.push_str("\\t"),
            other => out.push(other),
        }
    }
    out.push('"');
    out
}

fn push_indent(out: &mut String, level: usize) {
    for _ in 0..level {
        out.push_str("    ");
    }
}
