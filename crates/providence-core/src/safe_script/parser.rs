//! GDScript-style parser for Safe Scenario Actions.
//!
//! Parses `@persistent` state declarations and `func` definitions into
//! structured AST with line/column diagnostics and multi-error recovery.

use super::content_refs::{ContentNameIndex, ContentRefResolution};
use super::host_catalog::{HostParamKind, find_host_operation};
use super::lexer::{Token, TokenKind, lex};
use crate::model::{
    SafeActionContext, SafeActionParameter, SafeActionVisibility, SafeAssignOp, SafeAssignScope,
    SafeBinaryOp, SafeChoiceArm, SafeCollectionOp, SafeContentRef, SafeContentRefKind,
    SafeElifBranch, SafeExpr, SafeLiteralValue, SafeStateScope, SafeStmt, SafeUnaryOp,
    SafeValueArm, SafeValueType, SafeVarScope, ScenarioActionRecord, ScenarioStateVariable,
    StableId,
};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptDiagnostic {
    pub line: u32,
    pub column: u32,
    pub message: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub suggestion: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedScriptModule {
    pub state_variables: Vec<ScenarioStateVariable>,
    pub actions: Vec<ScenarioActionRecord>,
}

pub fn parse_script_module(
    source: &str,
    content_index: &ContentNameIndex,
    existing_state: &[ScenarioStateVariable],
    existing_actions: &[ScenarioActionRecord],
) -> Result<ParsedScriptModule, Vec<ScriptDiagnostic>> {
    let tokens = lex(source).map_err(|lex_errors| {
        lex_errors
            .into_iter()
            .map(|error| ScriptDiagnostic {
                line: error.line,
                column: error.column,
                message: error.message,
                suggestion: None,
            })
            .collect::<Vec<_>>()
    })?;
    let mut parser = Parser::new(tokens, content_index, existing_state, existing_actions);
    let module = parser.parse_module();
    if parser.errors.is_empty() {
        Ok(module)
    } else {
        Err(parser.errors)
    }
}

struct Parser<'a> {
    tokens: Vec<Token>,
    pos: usize,
    content_index: &'a ContentNameIndex,
    state_scopes: BTreeMap<String, SafeStateScope>,
    action_params: BTreeMap<String, Vec<String>>,
    current_params: BTreeSet<String>,
    current_locals: BTreeSet<String>,
    errors: Vec<ScriptDiagnostic>,
}

impl<'a> Parser<'a> {
    fn new(
        tokens: Vec<Token>,
        content_index: &'a ContentNameIndex,
        existing_state: &[ScenarioStateVariable],
        existing_actions: &[ScenarioActionRecord],
    ) -> Self {
        let mut state_scopes = BTreeMap::new();
        for variable in existing_state {
            state_scopes.insert(variable.name.clone(), variable.scope);
        }
        let mut action_params = BTreeMap::new();
        for action in existing_actions {
            action_params.insert(
                action.id.0.clone(),
                action.parameters.iter().map(|p| p.name.clone()).collect(),
            );
        }
        Self {
            tokens,
            pos: 0,
            content_index,
            state_scopes,
            action_params,
            current_params: BTreeSet::new(),
            current_locals: BTreeSet::new(),
            errors: Vec::new(),
        }
    }

    fn peek(&self) -> &Token {
        self.tokens
            .get(self.pos)
            .unwrap_or_else(|| self.tokens.last().expect("lexer emits Eof"))
    }

    fn peek_offset(&self, offset: usize) -> Option<&Token> {
        self.tokens.get(self.pos + offset)
    }

    fn advance(&mut self) -> Token {
        let token = self.peek().clone();
        if self.pos + 1 < self.tokens.len() {
            self.pos += 1;
        }
        token
    }

    fn error_here(&mut self, message: impl Into<String>, suggestion: Option<String>) {
        let token = self.peek();
        self.errors.push(ScriptDiagnostic {
            line: token.line,
            column: token.column,
            message: message.into(),
            suggestion,
        });
    }

    fn error_at(
        &mut self,
        line: u32,
        column: u32,
        message: impl Into<String>,
        suggestion: Option<String>,
    ) {
        self.errors.push(ScriptDiagnostic {
            line,
            column,
            message: message.into(),
            suggestion,
        });
    }

    fn skip_newlines(&mut self) {
        while matches!(self.peek().kind, TokenKind::Newline) {
            self.advance();
        }
    }

    fn skip_to_newline(&mut self) {
        while !matches!(
            self.peek().kind,
            TokenKind::Newline | TokenKind::Eof | TokenKind::Dedent
        ) {
            self.advance();
        }
        if matches!(self.peek().kind, TokenKind::Newline) {
            self.advance();
        }
    }

    fn expect_ident_word(&mut self, expected: &str) -> bool {
        if matches!(&self.peek().kind, TokenKind::Ident(word) if word == expected) {
            self.advance();
            true
        } else {
            self.error_here(format!("Expected '{expected}'."), None);
            false
        }
    }

    fn expect_kind(&mut self, expected: TokenKind, label: &str) -> bool {
        if self.peek().kind == expected {
            self.advance();
            true
        } else {
            self.error_here(format!("Expected {label}."), None);
            false
        }
    }

    fn parse_module(&mut self) -> ParsedScriptModule {
        let mut state_variables = Vec::new();
        let mut actions = Vec::new();
        self.prescan_signatures();

        while !matches!(self.peek().kind, TokenKind::Eof) {
            self.skip_newlines();
            let before = self.pos;
            match &self.peek().kind {
                TokenKind::Eof => break,
                TokenKind::Comment(_) => {
                    self.advance();
                }
                TokenKind::AtIdent(name) if name == "persistent" => {
                    if let Some(variable) = self.parse_persistent_var() {
                        self.state_scopes
                            .insert(variable.name.clone(), variable.scope);
                        state_variables.push(variable);
                    }
                }
                TokenKind::AtIdent(name) if name == "context" => {
                    let contexts = self.parse_context_decorator();
                    self.skip_newlines();
                    if matches!(&self.peek().kind, TokenKind::Ident(word) if word == "func") {
                        if let Some(action) = self.parse_func(Some(contexts)) {
                            actions.push(action);
                        }
                    } else {
                        self.error_here(
                            "Expected 'func ...' immediately after '@context(...)'.",
                            None,
                        );
                    }
                }
                TokenKind::Ident(word) if word == "func" => {
                    if let Some(action) = self.parse_func(None) {
                        actions.push(action);
                    }
                }
                _ => {
                    self.error_here(
                        "Expected '@persistent var ...' or 'func ...' at top level.",
                        None,
                    );
                    self.skip_to_newline();
                }
            }
            if self.pos == before && !matches!(self.peek().kind, TokenKind::Eof) {
                self.advance();
            }
        }
        ParsedScriptModule {
            state_variables,
            actions,
        }
    }

    fn prescan_signatures(&mut self) {
        let mut index = 0;
        while index < self.tokens.len() {
            if matches!(&self.tokens[index].kind, TokenKind::AtIdent(name) if name == "persistent")
            {
                let mut cursor = index + 1;
                let mut scope = SafeStateScope::Campaign;
                if matches!(
                    self.tokens.get(cursor).map(|t| &t.kind),
                    Some(TokenKind::LParen)
                ) {
                    if let Some(Token {
                        kind: TokenKind::Str(raw),
                        ..
                    }) = self.tokens.get(cursor + 1)
                    {
                        scope = parse_state_scope(raw).unwrap_or(SafeStateScope::Campaign);
                    }
                    cursor += 3;
                }
                if matches!(self.tokens.get(cursor).map(|t| &t.kind), Some(TokenKind::Ident(w)) if w == "var")
                    && let Some(Token {
                        kind: TokenKind::Ident(name),
                        ..
                    }) = self.tokens.get(cursor + 1)
                {
                    self.state_scopes.insert(name.clone(), scope);
                }
            } else if matches!(&self.tokens[index].kind, TokenKind::Ident(w) if w == "func")
                && let Some(Token {
                    kind: TokenKind::Ident(name),
                    ..
                }) = self.tokens.get(index + 1)
            {
                let mut cursor = index + 2;
                let mut params = Vec::new();
                if matches!(
                    self.tokens.get(cursor).map(|t| &t.kind),
                    Some(TokenKind::LParen)
                ) {
                    cursor += 1;
                    while cursor < self.tokens.len()
                        && !matches!(
                            self.tokens[cursor].kind,
                            TokenKind::RParen | TokenKind::Newline | TokenKind::Eof
                        )
                    {
                        if let TokenKind::Ident(param_name) = &self.tokens[cursor].kind {
                            params.push(param_name.clone());
                            cursor += 1;
                            while cursor < self.tokens.len()
                                && !matches!(
                                    self.tokens[cursor].kind,
                                    TokenKind::Comma | TokenKind::RParen
                                )
                            {
                                cursor += 1;
                            }
                            if matches!(
                                self.tokens.get(cursor).map(|t| &t.kind),
                                Some(TokenKind::Comma)
                            ) {
                                cursor += 1;
                            }
                        } else {
                            cursor += 1;
                        }
                    }
                }
                self.action_params.insert(name.clone(), params);
            }
            index += 1;
        }
    }

    fn parse_persistent_var(&mut self) -> Option<ScenarioStateVariable> {
        self.advance(); // @persistent
        let mut scope = SafeStateScope::Campaign;
        if matches!(self.peek().kind, TokenKind::LParen) {
            self.advance();
            if let TokenKind::Str(raw) = self.peek().kind.clone() {
                let token = self.advance();
                match parse_state_scope(&raw) {
                    Some(parsed) => scope = parsed,
                    None => self.error_at(
                        token.line,
                        token.column,
                        format!("Unknown persistent scope '{raw}'. Expected campaign, map, party, or action."),
                        None,
                    ),
                }
            } else {
                self.error_here("Expected quoted scope name inside @persistent(...).", None);
            }
            self.expect_kind(TokenKind::RParen, "')'");
        }
        if !self.expect_ident_word("var") {
            self.skip_to_newline();
            return None;
        }
        let name = self.expect_identifier("variable name")?;
        self.expect_kind(TokenKind::Colon, "':'");
        let value_type = self.parse_type_name().unwrap_or(SafeValueType::Int);
        self.expect_kind(TokenKind::Assign, "'='");
        let default_value = self.parse_literal_value().unwrap_or(SafeLiteralValue::Null);
        self.skip_newlines();
        Some(ScenarioStateVariable {
            scope,
            name,
            value_type,
            default_value,
            description: String::new(),
        })
    }

    fn parse_context_decorator(&mut self) -> Vec<SafeActionContext> {
        self.advance(); // @context
        let mut contexts = Vec::new();
        if !self.expect_kind(TokenKind::LParen, "'('") {
            self.skip_to_newline();
            return contexts;
        }
        while !matches!(
            self.peek().kind,
            TokenKind::RParen | TokenKind::Eof | TokenKind::Newline
        ) {
            if let TokenKind::Str(raw) = self.peek().kind.clone() {
                let token = self.advance();
                match parse_action_context(&raw) {
                    Some(ctx) => {
                        if !contexts.contains(&ctx) {
                            contexts.push(ctx);
                        }
                    }
                    None => self.error_at(
                        token.line,
                        token.column,
                        format!(
                            "Unknown @context value '{raw}'. Expected action, encounter, spell, item, monster-ai, lifecycle, or rule-modifier."
                        ),
                        None,
                    ),
                }
            } else {
                self.error_here("Expected quoted context name inside @context(...).", None);
                break;
            }
            if matches!(self.peek().kind, TokenKind::Comma) {
                self.advance();
            } else {
                break;
            }
        }
        self.expect_kind(TokenKind::RParen, "')'");
        contexts
    }

    fn parse_func(
        &mut self,
        decorated_contexts: Option<Vec<SafeActionContext>>,
    ) -> Option<ScenarioActionRecord> {
        self.advance(); // func
        let func_name = self.expect_identifier("function name")?;
        let visibility = if func_name.starts_with('_') {
            SafeActionVisibility::Private
        } else {
            SafeActionVisibility::Public
        };
        if !self.expect_kind(TokenKind::LParen, "'('") {
            self.skip_to_newline();
            return None;
        }
        let parameters = self.parse_parameters();
        let mut return_type = SafeValueType::Void;
        if matches!(self.peek().kind, TokenKind::Arrow) {
            self.advance();
            return_type = self.parse_type_name().unwrap_or(SafeValueType::Void);
        }
        if !self.expect_kind(TokenKind::Colon, "':'") {
            self.skip_to_newline();
            return None;
        }
        self.current_params = parameters.iter().map(|p| p.name.clone()).collect();
        self.current_locals.clear();
        let body = self.parse_block();
        self.current_params.clear();
        self.current_locals.clear();
        let allowed_contexts = match decorated_contexts {
            Some(list) if !list.is_empty() => list,
            _ => vec![SafeActionContext::Action, SafeActionContext::Encounter],
        };

        Some(ScenarioActionRecord {
            id: StableId(func_name.clone()),
            name: humanize_action_name(&func_name),
            description: String::new(),
            visibility,
            category: "story".into(),
            abi_version: 1,
            implementation_version: 1,
            state_schema_version: 1,
            parameters,
            return_type,
            allowed_contexts,
            body,
        })
    }

    fn parse_parameters(&mut self) -> Vec<SafeActionParameter> {
        let mut params = Vec::new();
        while !matches!(
            self.peek().kind,
            TokenKind::RParen | TokenKind::Eof | TokenKind::Newline
        ) {
            let Some(name) = self.expect_identifier("parameter name") else {
                break;
            };
            self.expect_kind(TokenKind::Colon, "':'");
            let value_type = self.parse_type_name().unwrap_or(SafeValueType::Int);
            params.push(SafeActionParameter {
                name,
                value_type,
                max_length: None,
            });
            if matches!(self.peek().kind, TokenKind::Comma) {
                self.advance();
            } else {
                break;
            }
        }
        self.expect_kind(TokenKind::RParen, "')'");
        params
    }

    fn parse_type_name(&mut self) -> Option<SafeValueType> {
        let token = self.peek().clone();
        let TokenKind::Ident(mut name) = token.kind else {
            self.error_here("Expected type name.", None);
            return None;
        };
        self.advance();
        if name == "Array" && matches!(self.peek().kind, TokenKind::LBracket) {
            self.advance();
            if let TokenKind::Ident(inner) = &self.peek().kind {
                name = format!("Array[{inner}]");
                self.advance();
            }
            self.expect_kind(TokenKind::RBracket, "']'");
        }
        match SafeValueType::from_gdscript_name(&name) {
            Some(ty) => Some(ty),
            None => {
                self.error_at(
                    token.line,
                    token.column,
                    format!("Unknown Safe value type '{name}'."),
                    None,
                );
                None
            }
        }
    }

    fn parse_block(&mut self) -> Vec<SafeStmt> {
        self.skip_newlines();
        if !matches!(self.peek().kind, TokenKind::Indent) {
            self.error_here("Expected indented block.", None);
            return Vec::new();
        }
        self.advance();
        let mut stmts = Vec::new();
        while !matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof) {
            self.skip_newlines();
            if matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof) {
                break;
            }
            let before = self.pos;
            if let Some(stmt) = self.parse_stmt() {
                stmts.push(stmt);
            }
            if self.pos == before && !matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof)
            {
                self.advance();
            }
        }
        if matches!(self.peek().kind, TokenKind::Dedent) {
            self.advance();
        }
        stmts
    }

    fn parse_stmt(&mut self) -> Option<SafeStmt> {
        match &self.peek().kind {
            TokenKind::Comment(text) => {
                let text = text.clone();
                self.advance();
                self.skip_newlines();
                Some(SafeStmt::Comment { text })
            }
            TokenKind::Ident(word) => match word.as_str() {
                "pass" => {
                    self.advance();
                    self.skip_newlines();
                    None
                }
                "var" => self.parse_var_stmt(),
                "if" => self.parse_if_stmt(),
                "while" => self.parse_while_stmt(),
                "for" => self.parse_for_stmt(),
                "match" => self.parse_match_stmt(),
                "return" => self.parse_return_stmt(),
                "halt" => self.parse_halt_stmt(),
                _ => self.parse_assign_or_call_stmt(),
            },
            _ => {
                self.error_here("Expected statement.", None);
                self.skip_to_newline();
                None
            }
        }
    }

    fn parse_var_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // var
        let name = self.expect_identifier("local variable name")?;
        let mut value_type = None;
        if matches!(self.peek().kind, TokenKind::Colon) {
            self.advance();
            if !matches!(self.peek().kind, TokenKind::Assign) {
                value_type = self.parse_type_name();
            }
        }
        self.expect_kind(TokenKind::Assign, "'='");
        self.current_locals.insert(name.clone());
        if let Some(stmt) = self.try_parse_call_stmt(Some(name.clone())) {
            return Some(stmt);
        }
        let value = self.parse_expr()?;
        self.skip_newlines();
        Some(SafeStmt::Let {
            name,
            value_type,
            value,
        })
    }

    fn parse_if_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // if
        let condition = self.parse_expr()?;
        self.expect_kind(TokenKind::Colon, "':'");
        let then_body = self.parse_block();
        let mut elif_branches = Vec::new();
        let mut else_body = Vec::new();
        while matches!(&self.peek().kind, TokenKind::Ident(w) if w == "elif") {
            self.advance();
            let elif_cond = self.parse_expr()?;
            self.expect_kind(TokenKind::Colon, "':'");
            let elif_body = self.parse_block();
            elif_branches.push(SafeElifBranch {
                condition: elif_cond,
                body: elif_body,
            });
        }
        if matches!(&self.peek().kind, TokenKind::Ident(w) if w == "else") {
            self.advance();
            self.expect_kind(TokenKind::Colon, "':'");
            else_body = self.parse_block();
        }
        Some(SafeStmt::If {
            condition,
            then_body,
            elif_branches,
            else_body,
        })
    }

    fn parse_while_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // while
        let condition = self.parse_expr()?;
        self.expect_kind(TokenKind::Colon, "':'");
        let body = self.parse_block();
        Some(SafeStmt::While { condition, body })
    }

    fn parse_for_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // for
        let item_name = self.expect_identifier("loop variable")?;
        self.expect_ident_word("in");
        let collection = self.parse_expr()?;
        self.expect_kind(TokenKind::Colon, "':'");
        let had_local = self.current_locals.contains(&item_name);
        self.current_locals.insert(item_name.clone());
        let body = self.parse_block();
        if !had_local {
            self.current_locals.remove(&item_name);
        }
        Some(SafeStmt::ForEach {
            item_name,
            collection,
            body,
        })
    }

    fn parse_match_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // match
        if matches!(&self.peek().kind, TokenKind::Ident(w) if w == "choose")
            && matches!(
                self.peek_offset(1).map(|t| &t.kind),
                Some(TokenKind::LParen)
            )
        {
            return self.parse_match_choose_stmt();
        }
        let subject = self.parse_expr()?;
        self.expect_kind(TokenKind::Colon, "':'");
        self.skip_newlines();
        if !matches!(self.peek().kind, TokenKind::Indent) {
            self.error_here("Expected indented match arms.", None);
            return None;
        }
        self.advance();
        let mut arms = Vec::new();
        let mut default_body = None;
        while !matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof) {
            self.skip_newlines();
            if matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof) {
                break;
            }
            if matches!(&self.peek().kind, TokenKind::Ident(w) if w == "_") {
                self.advance();
                self.expect_kind(TokenKind::Colon, "':'");
                default_body = Some(self.parse_block());
            } else if let Some(value) = self.parse_literal_value() {
                self.expect_kind(TokenKind::Colon, "':'");
                let body = self.parse_block();
                arms.push(SafeValueArm { value, body });
            } else {
                self.skip_to_newline();
            }
        }
        if matches!(self.peek().kind, TokenKind::Dedent) {
            self.advance();
        }
        Some(SafeStmt::MatchValue {
            subject,
            arms,
            default_body,
        })
    }

    fn parse_match_choose_stmt(&mut self) -> Option<SafeStmt> {
        let choose_tok = self.advance(); // choose
        self.expect_kind(TokenKind::LParen, "'('");
        let prompt = self.parse_expr()?;
        self.expect_kind(TokenKind::Comma, "','");
        self.expect_kind(TokenKind::LBracket, "'['");
        let mut declared_options = Vec::new();
        while !matches!(self.peek().kind, TokenKind::RBracket | TokenKind::Eof) {
            if let TokenKind::Str(label) = &self.peek().kind {
                declared_options.push(label.clone());
                self.advance();
            } else {
                self.error_here("Expected quoted choice option string.", None);
                break;
            }
            if matches!(self.peek().kind, TokenKind::Comma) {
                self.advance();
            } else {
                break;
            }
        }
        self.expect_kind(TokenKind::RBracket, "']'");
        self.expect_kind(TokenKind::RParen, "')'");
        self.expect_kind(TokenKind::Colon, "':'");
        self.skip_newlines();
        if !matches!(self.peek().kind, TokenKind::Indent) {
            self.error_here("Expected indented choice arms.", None);
            return None;
        }
        self.advance();
        let mut parsed_arms: BTreeMap<String, Vec<SafeStmt>> = BTreeMap::new();
        while !matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof) {
            self.skip_newlines();
            if matches!(self.peek().kind, TokenKind::Dedent | TokenKind::Eof) {
                break;
            }
            let arm_tok = self.peek().clone();
            let TokenKind::Str(label) = arm_tok.kind else {
                self.error_here("Expected quoted option label in match choose arm.", None);
                self.skip_to_newline();
                continue;
            };
            self.advance();
            self.expect_kind(TokenKind::Colon, "':'");
            let body = self.parse_block();
            if !declared_options.contains(&label) {
                self.error_at(
                    arm_tok.line,
                    arm_tok.column,
                    format!("Choice arm \"{label}\" is not in the choose(...) option list."),
                    None,
                );
            } else if parsed_arms.insert(label.clone(), body).is_some() {
                self.error_at(
                    arm_tok.line,
                    arm_tok.column,
                    format!("Duplicate choice arm \"{label}\"."),
                    None,
                );
            }
        }
        if matches!(self.peek().kind, TokenKind::Dedent) {
            self.advance();
        }
        let mut arms = Vec::new();
        for option in declared_options {
            match parsed_arms.remove(&option) {
                Some(body) => arms.push(SafeChoiceArm {
                    label: option,
                    body,
                }),
                None => self.error_at(
                    choose_tok.line,
                    choose_tok.column,
                    format!("Missing match choose arm for option \"{option}\"."),
                    None,
                ),
            }
        }
        Some(SafeStmt::MatchChoice { prompt, arms })
    }

    fn parse_return_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // return
        if matches!(
            self.peek().kind,
            TokenKind::Newline | TokenKind::Dedent | TokenKind::Eof
        ) {
            self.skip_newlines();
            return Some(SafeStmt::Return { value: None });
        }
        let value = self.parse_expr()?;
        self.skip_newlines();
        Some(SafeStmt::Return { value: Some(value) })
    }

    fn parse_halt_stmt(&mut self) -> Option<SafeStmt> {
        self.advance(); // halt
        let outcome = if matches!(
            self.peek().kind,
            TokenKind::Newline | TokenKind::Dedent | TokenKind::Eof
        ) {
            SafeLiteralValue::Null
        } else {
            self.parse_literal_value().unwrap_or(SafeLiteralValue::Null)
        };
        self.skip_newlines();
        Some(SafeStmt::Halt { outcome })
    }

    fn parse_assign_or_call_stmt(&mut self) -> Option<SafeStmt> {
        if let Some(stmt) = self.try_parse_call_stmt(None) {
            return Some(stmt);
        }
        let name_tok = self.advance();
        let TokenKind::Ident(name) = name_tok.kind else {
            return None;
        };
        let operator = match self.peek().kind {
            TokenKind::Assign => SafeAssignOp::Set,
            TokenKind::PlusAssign => SafeAssignOp::AddAssign,
            TokenKind::MinusAssign => SafeAssignOp::SubAssign,
            _ => {
                self.error_here("Expected '=', '+=', '-=', or '(' after identifier.", None);
                self.skip_to_newline();
                return None;
            }
        };
        self.advance();
        if operator == SafeAssignOp::Set
            && !self.state_scopes.contains_key(&name)
            && let Some(stmt) = self.try_parse_call_stmt(Some(name.clone()))
        {
            return Some(stmt);
        }
        let value = self.parse_expr()?;
        self.skip_newlines();
        if let Some(&state_scope) = self.state_scopes.get(&name) {
            Some(SafeStmt::Assign {
                scope: SafeAssignScope::Persistent,
                state_scope: Some(state_scope),
                owner_id: None,
                name,
                operator,
                value,
            })
        } else {
            Some(SafeStmt::Assign {
                scope: SafeAssignScope::Local,
                state_scope: None,
                owner_id: None,
                name,
                operator,
                value,
            })
        }
    }

    fn try_parse_call_stmt(&mut self, result: Option<String>) -> Option<SafeStmt> {
        let TokenKind::Ident(callee) = self.peek().kind.clone() else {
            return None;
        };
        if !matches!(
            self.peek_offset(1).map(|t| &t.kind),
            Some(TokenKind::LParen)
        ) {
            return None;
        }
        if SafeContentRefKind::from_domain_name(&callee).is_some()
            || matches!(callee.as_str(), "count" | "any" | "all" | "first")
        {
            return None;
        }
        let tok = self.advance(); // callee
        self.advance(); // '('
        let mut positional = Vec::new();
        while !matches!(self.peek().kind, TokenKind::RParen | TokenKind::Eof) {
            if let Some(expr) = self.parse_expr() {
                positional.push(expr);
            } else {
                break;
            }
            if matches!(self.peek().kind, TokenKind::Comma) {
                self.advance();
            } else {
                break;
            }
        }
        self.expect_kind(TokenKind::RParen, "')'");
        self.skip_newlines();

        if let Some(host_op) = find_host_operation(&callee) {
            let mut arguments = BTreeMap::new();
            for (index, expr) in positional.into_iter().enumerate() {
                if let Some(param) = host_op.params.get(index) {
                    if let HostParamKind::ContentRef(expected_kind) = param.kind
                        && let SafeExpr::ContentRef { reference } = &expr
                        && reference.kind != expected_kind
                    {
                        self.error_at(
                            tok.line,
                            tok.column,
                            format!(
                                "Argument '{}' of '{}' expects {} reference, found {}.",
                                param.name,
                                host_op.name,
                                expected_kind.domain_name(),
                                reference.kind.domain_name()
                            ),
                            None,
                        );
                    }
                    arguments.insert(param.wire_name.to_string(), expr);
                } else {
                    self.error_at(
                        tok.line,
                        tok.column,
                        format!("Too many arguments passed to '{}'.", host_op.name),
                        None,
                    );
                }
            }
            return Some(SafeStmt::Operation {
                operation: host_op.name.to_string(),
                arguments,
                result,
            });
        }

        let param_names = self.action_params.get(&callee).cloned().unwrap_or_default();
        let mut arguments = BTreeMap::new();
        for (index, expr) in positional.into_iter().enumerate() {
            let key = param_names
                .get(index)
                .cloned()
                .unwrap_or_else(|| format!("arg{index}"));
            arguments.insert(key, expr);
        }
        Some(SafeStmt::CallAction {
            action_id: StableId(callee),
            arguments,
            result,
        })
    }

    fn parse_expr(&mut self) -> Option<SafeExpr> {
        self.parse_or_expr()
    }

    fn parse_or_expr(&mut self) -> Option<SafeExpr> {
        let mut left = self.parse_and_expr()?;
        while matches!(&self.peek().kind, TokenKind::Ident(w) if w == "or") {
            self.advance();
            let right = self.parse_and_expr()?;
            left = SafeExpr::Binary {
                operator: SafeBinaryOp::Or,
                left: Box::new(left),
                right: Box::new(right),
            };
        }
        Some(left)
    }

    fn parse_and_expr(&mut self) -> Option<SafeExpr> {
        let mut left = self.parse_not_expr()?;
        while matches!(&self.peek().kind, TokenKind::Ident(w) if w == "and") {
            self.advance();
            let right = self.parse_not_expr()?;
            left = SafeExpr::Binary {
                operator: SafeBinaryOp::And,
                left: Box::new(left),
                right: Box::new(right),
            };
        }
        Some(left)
    }

    fn parse_not_expr(&mut self) -> Option<SafeExpr> {
        if matches!(&self.peek().kind, TokenKind::Ident(w) if w == "not") {
            self.advance();
            let operand = self.parse_not_expr()?;
            return Some(SafeExpr::Unary {
                operator: SafeUnaryOp::Not,
                operand: Box::new(operand),
            });
        }
        self.parse_comparison_expr()
    }

    fn parse_comparison_expr(&mut self) -> Option<SafeExpr> {
        let mut left = self.parse_additive_expr()?;
        while let Some(op) = match self.peek().kind {
            TokenKind::Eq => Some(SafeBinaryOp::Eq),
            TokenKind::Ne => Some(SafeBinaryOp::Ne),
            TokenKind::Lt => Some(SafeBinaryOp::Lt),
            TokenKind::Le => Some(SafeBinaryOp::Le),
            TokenKind::Gt => Some(SafeBinaryOp::Gt),
            TokenKind::Ge => Some(SafeBinaryOp::Ge),
            _ => None,
        } {
            self.advance();
            let right = self.parse_additive_expr()?;
            left = SafeExpr::Binary {
                operator: op,
                left: Box::new(left),
                right: Box::new(right),
            };
        }
        Some(left)
    }

    fn parse_additive_expr(&mut self) -> Option<SafeExpr> {
        let mut left = self.parse_multiplicative_expr()?;
        while let Some(op) = match self.peek().kind {
            TokenKind::Plus => Some(SafeBinaryOp::Add),
            TokenKind::Minus => Some(SafeBinaryOp::Sub),
            _ => None,
        } {
            self.advance();
            let right = self.parse_multiplicative_expr()?;
            left = SafeExpr::Binary {
                operator: op,
                left: Box::new(left),
                right: Box::new(right),
            };
        }
        Some(left)
    }

    fn parse_multiplicative_expr(&mut self) -> Option<SafeExpr> {
        let mut left = self.parse_unary_expr()?;
        while let Some(op) = match self.peek().kind {
            TokenKind::Star => Some(SafeBinaryOp::Mul),
            TokenKind::Slash => Some(SafeBinaryOp::Div),
            _ => None,
        } {
            self.advance();
            let right = self.parse_unary_expr()?;
            left = SafeExpr::Binary {
                operator: op,
                left: Box::new(left),
                right: Box::new(right),
            };
        }
        Some(left)
    }

    fn parse_unary_expr(&mut self) -> Option<SafeExpr> {
        if matches!(self.peek().kind, TokenKind::Minus) {
            self.advance();
            let operand = self.parse_unary_expr()?;
            return Some(SafeExpr::Unary {
                operator: SafeUnaryOp::Neg,
                operand: Box::new(operand),
            });
        }
        self.parse_postfix_expr()
    }

    fn parse_postfix_expr(&mut self) -> Option<SafeExpr> {
        let mut expr = self.parse_primary_expr()?;
        while matches!(self.peek().kind, TokenKind::Dot) {
            self.advance();
            let member = self.expect_identifier("member name")?;
            expr = SafeExpr::Member {
                object: Box::new(expr),
                member,
            };
        }
        Some(expr)
    }

    fn parse_primary_expr(&mut self) -> Option<SafeExpr> {
        let token = self.peek().clone();
        match token.kind {
            TokenKind::Int(value) => {
                self.advance();
                Some(SafeExpr::Literal {
                    value: SafeLiteralValue::Int(value),
                })
            }
            TokenKind::Str(value) => {
                self.advance();
                Some(SafeExpr::Literal {
                    value: SafeLiteralValue::String(value),
                })
            }
            TokenKind::LParen => {
                self.advance();
                let inner = self.parse_expr()?;
                self.expect_kind(TokenKind::RParen, "')'");
                Some(inner)
            }
            TokenKind::LBracket => self.parse_array_expr(),
            TokenKind::LBrace => self.parse_record_expr(),
            TokenKind::Ident(ref word) if word == "true" => {
                self.advance();
                Some(SafeExpr::Literal {
                    value: SafeLiteralValue::Bool(true),
                })
            }
            TokenKind::Ident(ref word) if word == "false" => {
                self.advance();
                Some(SafeExpr::Literal {
                    value: SafeLiteralValue::Bool(false),
                })
            }
            TokenKind::Ident(ref word) if word == "null" => {
                self.advance();
                Some(SafeExpr::Literal {
                    value: SafeLiteralValue::Null,
                })
            }
            TokenKind::Ident(ref word)
                if matches!(word.as_str(), "count" | "any" | "all" | "first")
                    && matches!(
                        self.peek_offset(1).map(|t| &t.kind),
                        Some(TokenKind::LParen)
                    ) =>
            {
                self.parse_collection_expr()
            }
            TokenKind::Ident(ref word)
                if word == "ctx"
                    && matches!(self.peek_offset(1).map(|t| &t.kind), Some(TokenKind::Dot)) =>
            {
                self.advance(); // ctx
                self.advance(); // .
                let field = self.expect_identifier("context field name")?;
                Some(SafeExpr::Variable {
                    scope: SafeVarScope::Context,
                    state_scope: None,
                    owner_id: None,
                    name: field,
                })
            }
            TokenKind::Ident(ref word) => {
                if let Some(kind) = SafeContentRefKind::from_domain_name(word) {
                    return self.parse_content_ref_expr(kind);
                }
                self.advance();
                Some(self.resolve_variable_expr(word))
            }
            _ => {
                self.error_here("Expected expression.", None);
                None
            }
        }
    }

    fn parse_content_ref_expr(&mut self, kind: SafeContentRefKind) -> Option<SafeExpr> {
        let domain_tok = self.advance();
        if matches!(self.peek().kind, TokenKind::Dot) {
            self.advance();
            let slug_tok = self.peek().clone();
            let slug = self.expect_identifier("content reference slug")?;
            return match self.content_index.resolve_by_slug(kind, &slug) {
                ContentRefResolution::Resolved(reference) => {
                    Some(SafeExpr::ContentRef { reference })
                }
                ContentRefResolution::Ambiguous { candidates } => {
                    let list = candidates
                        .iter()
                        .map(|id| format!("{}({id})", kind.domain_name()))
                        .collect::<Vec<_>>()
                        .join(", ");
                    self.error_at(
                        slug_tok.line,
                        slug_tok.column,
                        format!(
                            "Ambiguous {} reference '{}.{}'; matches {list}.",
                            kind.domain_name(),
                            kind.domain_name(),
                            slug
                        ),
                        candidates
                            .first()
                            .map(|id| format!("{}({id})", kind.domain_name())),
                    );
                    None
                }
                ContentRefResolution::NotFound { suggestion } => {
                    let hint = suggestion
                        .as_ref()
                        .map(|name| format!("{}.{name}", kind.domain_name()));
                    self.error_at(
                        slug_tok.line,
                        slug_tok.column,
                        format!(
                            "Unknown {} '{}.{}'.",
                            kind.domain_name(),
                            kind.domain_name(),
                            slug
                        ),
                        hint,
                    );
                    None
                }
            };
        }
        if matches!(self.peek().kind, TokenKind::LParen) {
            self.advance();
            let id_tok = self.peek().clone();
            if let TokenKind::Str(raw_str) = id_tok.kind {
                self.advance();
                self.expect_kind(TokenKind::RParen, "')'");
                return match self.content_index.resolve_by_string_id(kind, &raw_str) {
                    ContentRefResolution::Resolved(reference) => {
                        Some(SafeExpr::ContentRef { reference })
                    }
                    ContentRefResolution::NotFound { suggestion } => {
                        self.error_at(
                            id_tok.line,
                            id_tok.column,
                            format!(
                                "Unknown {} record {}(\"{raw_str}\").",
                                kind.domain_name(),
                                kind.domain_name()
                            ),
                            suggestion.map(|s| format!("{}(\"{s}\")", kind.domain_name())),
                        );
                        Some(SafeExpr::ContentRef {
                            reference: SafeContentRef {
                                kind,
                                target: StableId(raw_str),
                            },
                        })
                    }
                    ContentRefResolution::Ambiguous { .. } => None,
                };
            }
            let TokenKind::Int(raw_id) = id_tok.kind else {
                self.error_here(
                    if kind == SafeContentRefKind::StatusEffect {
                        "Expected quoted StatusEffect ID."
                    } else {
                        "Expected non-negative integer record ID."
                    },
                    None,
                );
                return None;
            };
            self.advance();
            self.expect_kind(TokenKind::RParen, "')'");
            let Ok(id) = u32::try_from(raw_id) else {
                self.error_at(
                    id_tok.line,
                    id_tok.column,
                    "Record ID must be non-negative.",
                    None,
                );
                return None;
            };
            return match self.content_index.resolve_by_id(kind, id) {
                ContentRefResolution::Resolved(reference) => {
                    Some(SafeExpr::ContentRef { reference })
                }
                ContentRefResolution::NotFound { .. } | ContentRefResolution::Ambiguous { .. } => {
                    self.error_at(
                        id_tok.line,
                        id_tok.column,
                        format!(
                            "Unknown {} record {}({id}).",
                            kind.domain_name(),
                            kind.domain_name()
                        ),
                        None,
                    );
                    Some(SafeExpr::ContentRef {
                        reference: SafeContentRef {
                            kind,
                            target: StableId(format!(
                                "{}:{id}",
                                kind.domain_name().to_ascii_lowercase()
                            )),
                        },
                    })
                }
            };
        }
        self.error_at(
            domain_tok.line,
            domain_tok.column,
            format!("Expected '.slug' or '(id)' after '{}'.", kind.domain_name()),
            None,
        );
        None
    }

    fn resolve_variable_expr(&self, name: &str) -> SafeExpr {
        if self.current_locals.contains(name) {
            SafeExpr::Variable {
                scope: SafeVarScope::Local,
                state_scope: None,
                owner_id: None,
                name: name.to_string(),
            }
        } else if self.current_params.contains(name) {
            SafeExpr::Variable {
                scope: SafeVarScope::Parameter,
                state_scope: None,
                owner_id: None,
                name: name.to_string(),
            }
        } else if let Some(&state_scope) = self.state_scopes.get(name) {
            SafeExpr::Variable {
                scope: SafeVarScope::Persistent,
                state_scope: Some(state_scope),
                owner_id: None,
                name: name.to_string(),
            }
        } else {
            SafeExpr::Variable {
                scope: SafeVarScope::Local,
                state_scope: None,
                owner_id: None,
                name: name.to_string(),
            }
        }
    }

    fn parse_array_expr(&mut self) -> Option<SafeExpr> {
        self.advance(); // '['
        let mut values = Vec::new();
        while !matches!(self.peek().kind, TokenKind::RBracket | TokenKind::Eof) {
            values.push(self.parse_expr()?);
            if matches!(self.peek().kind, TokenKind::Comma) {
                self.advance();
            } else {
                break;
            }
        }
        self.expect_kind(TokenKind::RBracket, "']'");
        Some(SafeExpr::Array { values })
    }

    fn parse_record_expr(&mut self) -> Option<SafeExpr> {
        self.advance(); // '{'
        let mut fields = BTreeMap::new();
        while !matches!(self.peek().kind, TokenKind::RBrace | TokenKind::Eof) {
            let TokenKind::Str(key) = self.peek().kind.clone() else {
                self.error_here("Expected quoted record field key.", None);
                break;
            };
            self.advance();
            self.expect_kind(TokenKind::Colon, "':'");
            let value = self.parse_expr()?;
            fields.insert(key, value);
            if matches!(self.peek().kind, TokenKind::Comma) {
                self.advance();
            } else {
                break;
            }
        }
        self.expect_kind(TokenKind::RBrace, "'}'");
        Some(SafeExpr::Record { fields })
    }

    fn parse_collection_expr(&mut self) -> Option<SafeExpr> {
        let TokenKind::Ident(op_name) = self.advance().kind else {
            return None;
        };
        let operation = match op_name.as_str() {
            "count" => SafeCollectionOp::Count,
            "any" => SafeCollectionOp::Any,
            "all" => SafeCollectionOp::All,
            _ => SafeCollectionOp::First,
        };
        self.expect_kind(TokenKind::LParen, "'('");
        let collection = self.parse_expr()?;
        let (item_name, predicate) = if matches!(self.peek().kind, TokenKind::Comma) {
            self.advance();
            let item = self.expect_identifier("predicate variable")?;
            self.expect_kind(TokenKind::Arrow, "'->'");
            let had_local = self.current_locals.contains(&item);
            self.current_locals.insert(item.clone());
            let pred = self.parse_expr()?;
            if !had_local {
                self.current_locals.remove(&item);
            }
            (Some(item), Some(Box::new(pred)))
        } else {
            (None, None)
        };
        self.expect_kind(TokenKind::RParen, "')'");
        Some(SafeExpr::Collection {
            operation,
            collection: Box::new(collection),
            item_name,
            predicate,
        })
    }

    fn parse_literal_value(&mut self) -> Option<SafeLiteralValue> {
        match self.peek().kind.clone() {
            TokenKind::Int(v) => {
                self.advance();
                Some(SafeLiteralValue::Int(v))
            }
            TokenKind::Minus => {
                self.advance();
                if let TokenKind::Int(v) = self.peek().kind {
                    self.advance();
                    Some(SafeLiteralValue::Int(-v))
                } else {
                    self.error_here("Expected integer after '-'.", None);
                    None
                }
            }
            TokenKind::Str(v) => {
                self.advance();
                Some(SafeLiteralValue::String(v))
            }
            TokenKind::Ident(w) if w == "true" => {
                self.advance();
                Some(SafeLiteralValue::Bool(true))
            }
            TokenKind::Ident(w) if w == "false" => {
                self.advance();
                Some(SafeLiteralValue::Bool(false))
            }
            TokenKind::Ident(w) if w == "null" => {
                self.advance();
                Some(SafeLiteralValue::Null)
            }
            _ => {
                self.error_here("Expected literal value.", None);
                None
            }
        }
    }

    fn expect_identifier(&mut self, label: &str) -> Option<String> {
        if let TokenKind::Ident(name) = self.peek().kind.clone() {
            self.advance();
            Some(name)
        } else {
            self.error_here(format!("Expected {label}."), None);
            None
        }
    }
}

fn parse_state_scope(raw: &str) -> Option<SafeStateScope> {
    match raw {
        "campaign" | "world" => Some(SafeStateScope::Campaign),
        "map" => Some(SafeStateScope::Map),
        "party" => Some(SafeStateScope::Party),
        "action" => Some(SafeStateScope::Action),
        _ => None,
    }
}

fn parse_action_context(raw: &str) -> Option<SafeActionContext> {
    match raw {
        "action" => Some(SafeActionContext::Action),
        "encounter" => Some(SafeActionContext::Encounter),
        "spell" => Some(SafeActionContext::Spell),
        "item" => Some(SafeActionContext::Item),
        "monster-ai" => Some(SafeActionContext::MonsterAi),
        "lifecycle" => Some(SafeActionContext::Lifecycle),
        "rule-modifier" => Some(SafeActionContext::RuleModifier),
        _ => None,
    }
}

fn humanize_action_name(slug: &str) -> String {
    slug.trim_start_matches('_')
        .split('_')
        .filter(|part| !part.is_empty())
        .map(|part| {
            let mut chars = part.chars();
            match chars.next() {
                Some(first) => format!("{}{}", first.to_ascii_uppercase(), chars.as_str()),
                None => String::new(),
            }
        })
        .collect::<Vec<_>>()
        .join(" ")
}
