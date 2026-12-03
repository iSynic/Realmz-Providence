//! MCP capability registrations for Rebuilt Enhanced authoring routes
//! (AuthoringTarget, Safe Scenario Actions, Persistent State Variables,
//! Enhanced Timelines, Phase 3 Status Effects & Forms, and Record Script Hooks).

pub(super) const READS: &[(&str, &str, &str)] = &[
    (
        "authoring-target.get",
        "Read the project authoring target (classic-compatible or rebuilt-enhanced).",
        "",
    ),
    (
        "scenario-action.host-catalog",
        "List all 34 Safe Scenario Action host operations with groups, typed parameters, return types, allowed contexts, and yield flags.",
        "",
    ),
    (
        "scenario-action.list",
        "Browse Safe Scenario Actions with parameter counts, step counts, caller counts, and active problem counts.",
        "query? offset:integer? limit:integer?",
    ),
    (
        "scenario-action.open",
        "Read a Safe Scenario Action's structured outline, formatted GDScript source, references, callers, and diagnostics.",
        "id",
    ),
    (
        "state-variable.list",
        "List persistent Safe Scenario state variable definitions across campaign, map, party, and action scopes.",
        "",
    ),
    (
        "enhanced-timeline.open",
        "Read the Rebuilt Enhanced timeline attached to an Action Point, Extra Action Point, or Encounter result.",
        "ownerId",
    ),
    (
        "enhanced-timeline.counts",
        "Read the step count of each of an Encounter's four result timelines; null marks a result that runs its Classic steps.",
        "encounter",
    ),
    (
        "status-effect.list",
        "Browse Phase 3 Status Effects and Shapeshift Forms plus canonical traits, spell schools, hook keys, and actor stats catalogs.",
        "query? kind? offset:integer? limit:integer?",
    ),
    (
        "status-effect.open",
        "Read a Phase 3 Status Effect or Form definition, qualified ID, references, callers, diagnostics, field issues, action names, and eligible hook actions.",
        "id",
    ),
    (
        "status-effect.check-draft",
        "Check an unsaved Status Effect draft without storing it and return only its field issues, including an ID another effect already uses and hooks bound to missing actions. savedId names the record the draft edits; newActionIds names actions the same Apply creates.",
        "draft:object savedId? newActionIds:array?",
    ),
    (
        "script-hooks.get",
        "Read Phase 3 Record Script Hooks bound to a Spell, Item, or Monster with slot contracts, eligible actions, yield chains, and diagnostics.",
        "ownerKind ownerId",
    ),
];

pub(super) const EDITS: &[(&str, &str, &str)] = &[
    (
        "authoring-target.set",
        "Switch the project authoring target between classic-compatible and rebuilt-enhanced as one shared Undo entry. Classic records remain preserved.",
        "target",
    ),
    (
        "scenario-action.apply-outline",
        "Create or update a Safe Scenario Action from its structured outline AST. With create, an ID already in use is rejected instead of replaced. Requires rebuilt-enhanced authoring target.",
        "action:object create:boolean?",
    ),
    (
        "scenario-action.apply-code",
        "Parse, typecheck, and apply Safe Scenario Actions and @persistent state variables from GDScript-style Safe DSL source. Requires rebuilt-enhanced authoring target.",
        "code",
    ),
    (
        "scenario-action.delete",
        "Delete a Safe Scenario Action by stable ID; rejects deletion while callers still reference it.",
        "id",
    ),
    (
        "state-variable.upsert",
        "Create or update a persistent Safe Scenario state variable definition. Requires rebuilt-enhanced authoring target.",
        "variable:object",
    ),
    (
        "state-variable.delete",
        "Delete a persistent Safe Scenario state variable by scope and name.",
        "scope name",
    ),
    (
        "enhanced-timeline.upsert",
        "Create or replace a Rebuilt Enhanced timeline (supporting >8 steps and call-scenario-action) for an AP, XAP, or Encounter result.",
        "timeline:object",
    ),
    (
        "enhanced-timeline.clear",
        "Clear the Rebuilt Enhanced timeline for an AP, XAP, or Encounter result, restoring Classic step behavior.",
        "ownerId",
    ),
    (
        "status-effect.upsert",
        "Create or update a Phase 3 Status Effect or Shapeshift Form definition, creating newActions for its hooks in the same Undo step. With create, an ID already in use is rejected instead of replaced. Requires rebuilt-enhanced authoring target.",
        "effect:object create:boolean? newActions:array?",
    ),
    (
        "status-effect.delete",
        "Delete a Phase 3 Status Effect or Form definition by ID.",
        "id",
    ),
    (
        "script-hooks.set",
        "Bind or clear Phase 3 Record Script Hooks on a Spell, Item, or Monster. Requires rebuilt-enhanced authoring target.",
        "ownerKind ownerId hooks:object",
    ),
];
