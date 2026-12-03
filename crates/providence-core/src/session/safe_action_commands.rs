//! Expected-revision authoring commands for `AuthoringTarget`, Safe Scenario
//! Actions, persistent state variables, and `RebuiltEnhanced` timelines.

use super::{EditorCommand, EditorSession, SessionError};
use crate::model::{
    AuthoringTarget, EnhancedProgramTimeline, MAX_STATUS_EFFECTS, RecordHookOwnerKind,
    RecordScriptHooks, SafeStateScope, ScenarioActionRecord, ScenarioStateVariable, StableId,
    StatusEffectKind, StatusEffectRecord,
};
use crate::validation::FieldSegment;
use std::collections::BTreeMap;

impl EditorSession {
    pub(super) fn set_authoring_target(
        &mut self,
        target: AuthoringTarget,
    ) -> Result<Vec<StableId>, SessionError> {
        if target == AuthoringTarget::ClassicCompatible
            && (!self.snapshot.scenario_actions.is_empty()
                || !self.snapshot.state_definitions.is_empty()
                || !self.snapshot.enhanced_timelines.is_empty()
                || !self.snapshot.status_effects.is_empty()
                || !self.snapshot.record_script_hooks.is_empty())
        {
            return Err(SessionError::InvalidSafeAction(
                "Cannot switch to Classic Compatible while Scenario Actions, persistent state variables, Enhanced timelines, Status Effects, or Script Hooks exist. Clear them first."
                    .into(),
            ));
        }
        self.snapshot.authoring_target = target;
        Ok(vec![self.snapshot.project_id.clone()])
    }

    pub(super) fn upsert_scenario_action(
        &mut self,
        action: ScenarioActionRecord,
        create: bool,
    ) -> Result<Vec<StableId>, SessionError> {
        self.require_rebuilt_enhanced("Scenario Actions")?;
        self.check_new_scenario_action(&action, create)?;
        let changed = StableId(format!("scenario-action:{}", action.id.0));
        if let Some(existing) = self
            .snapshot
            .scenario_actions
            .iter_mut()
            .find(|item| item.id == action.id)
        {
            *existing = action;
        } else {
            self.snapshot.scenario_actions.push(action);
        }
        self.snapshot.normalize();
        Ok(vec![changed])
    }

    /// `create` asks for a new record: an ID that already names an action is
    /// rejected rather than replaced.
    fn check_new_scenario_action(
        &self,
        action: &ScenarioActionRecord,
        create: bool,
    ) -> Result<(), SessionError> {
        if action.id.0.trim().is_empty() || action.id.0.starts_with("realmz.") {
            return Err(SessionError::InvalidSafeAction(
                "Scenario Action ID must be non-empty and cannot start with 'realmz.'.".into(),
            ));
        }
        if create
            && self
                .snapshot
                .scenario_actions
                .iter()
                .any(|item| item.id == action.id)
        {
            return Err(SessionError::InvalidSafeAction(format!(
                "Another Scenario Action already uses the ID '{}'.",
                action.id.0
            )));
        }
        Ok(())
    }

    pub(super) fn delete_scenario_action(
        &mut self,
        id: StableId,
    ) -> Result<Vec<StableId>, SessionError> {
        let before = self.snapshot.scenario_actions.len();
        self.snapshot.scenario_actions.retain(|item| item.id != id);
        if self.snapshot.scenario_actions.len() == before {
            return Err(SessionError::SafeActionNotFound(StableId(format!(
                "scenario-action:{}",
                id.0
            ))));
        }
        Ok(vec![StableId(format!("scenario-action:{}", id.0))])
    }

    pub(super) fn upsert_state_variable(
        &mut self,
        variable: ScenarioStateVariable,
    ) -> Result<Vec<StableId>, SessionError> {
        self.require_rebuilt_enhanced("Persistent state variables")?;
        if variable.name.trim().is_empty() {
            return Err(SessionError::InvalidSafeAction(
                "Persistent state variable name must be non-empty.".into(),
            ));
        }
        let changed = StableId(format!(
            "state-variable:{}:{}",
            variable.scope.as_rebuilt_str(),
            variable.name
        ));
        if let Some(existing) = self
            .snapshot
            .state_definitions
            .iter_mut()
            .find(|item| item.scope == variable.scope && item.name == variable.name)
        {
            *existing = variable;
        } else {
            self.snapshot.state_definitions.push(variable);
        }
        self.snapshot.normalize();
        Ok(vec![changed])
    }

    pub(super) fn delete_state_variable(
        &mut self,
        scope: SafeStateScope,
        name: String,
    ) -> Result<Vec<StableId>, SessionError> {
        let before = self.snapshot.state_definitions.len();
        self.snapshot
            .state_definitions
            .retain(|item| !(item.scope == scope && item.name == name));
        if self.snapshot.state_definitions.len() == before {
            return Err(SessionError::SafeActionNotFound(StableId(format!(
                "state-variable:{}:{name}",
                scope.as_rebuilt_str()
            ))));
        }
        Ok(vec![StableId(format!(
            "state-variable:{}:{name}",
            scope.as_rebuilt_str()
        ))])
    }

    pub(super) fn upsert_enhanced_timeline(
        &mut self,
        timeline: EnhancedProgramTimeline,
    ) -> Result<Vec<StableId>, SessionError> {
        self.require_rebuilt_enhanced("Enhanced timelines")?;
        if timeline.steps.len() > 4096 {
            return Err(SessionError::InvalidSafeAction(
                "Enhanced timeline cannot exceed 4,096 steps.".into(),
            ));
        }
        let changed = timeline.owner_id.clone();
        if let Some(existing) = self
            .snapshot
            .enhanced_timelines
            .iter_mut()
            .find(|item| item.owner_id == timeline.owner_id)
        {
            *existing = timeline;
        } else {
            self.snapshot.enhanced_timelines.push(timeline);
        }
        self.snapshot.normalize();
        Ok(vec![changed])
    }

    pub(super) fn apply_record_with_enhanced_timeline(
        &mut self,
        record: EditorCommand,
        timeline: EnhancedProgramTimeline,
    ) -> Result<Vec<StableId>, SessionError> {
        let owner = match &record {
            EditorCommand::ApplyActionPointDraft { draft } => &draft.source,
            EditorCommand::ApplyExtraActionPointDraft { draft } => &draft.source,
            EditorCommand::ApplySimpleEncounterDraft { draft } => &draft.source,
            EditorCommand::ApplyComplexEncounterDraft { draft } => &draft.source,
            _ => {
                return Err(SessionError::InvalidSafeAction(
                    "Only a script record draft can be applied with its Enhanced timeline.".into(),
                ));
            }
        };
        // A record owns its own timeline and its encounter results' timelines.
        let owned = timeline.owner_id == *owner
            || timeline
                .owner_id
                .0
                .starts_with(&format!("{}:result:", owner.0));
        if !owned {
            return Err(SessionError::InvalidSafeAction(format!(
                "Timeline {} does not belong to {}.",
                timeline.owner_id.0, owner.0
            )));
        }
        // The caller restores the snapshot if either half is refused.
        let mut changed = self.apply_domain_command(record)?;
        for identity in self.upsert_enhanced_timeline(timeline)? {
            if !changed.contains(&identity) {
                changed.push(identity);
            }
        }
        Ok(changed)
    }

    pub(super) fn clear_enhanced_timeline(
        &mut self,
        owner_id: StableId,
    ) -> Result<Vec<StableId>, SessionError> {
        self.snapshot
            .enhanced_timelines
            .retain(|item| item.owner_id != owner_id);
        Ok(vec![owner_id])
    }

    /// Copy From's Apply: the draft, the copied result timelines and the open
    /// result's steps land together. The caller restores the snapshot if any
    /// part is refused.
    pub(super) fn apply_encounter_draft_copying_results(
        &mut self,
        record: EditorCommand,
        source: &StableId,
        timeline: Option<EnhancedProgramTimeline>,
    ) -> Result<Vec<StableId>, SessionError> {
        let target = match &record {
            EditorCommand::ApplySimpleEncounterDraft { draft } => draft.source.clone(),
            EditorCommand::ApplyComplexEncounterDraft { draft } => draft.source.clone(),
            _ => {
                return Err(SessionError::InvalidSafeAction(
                    "Only a Simple or Complex Encounter draft can copy result programs.".into(),
                ));
            }
        };
        if *source == target {
            return Err(SessionError::InvalidSafeAction(
                "An encounter cannot copy result programs from itself.".into(),
            ));
        }
        self.require_same_kind_encounters(source, &target)?;
        let copied = self.copy_result_timelines(source, &target);
        let mut changed = match timeline {
            Some(timeline) => self.apply_record_with_enhanced_timeline(record, timeline)?,
            None => self.apply_domain_command(record)?,
        };
        for identity in copied {
            if !changed.contains(&identity) {
                changed.push(identity);
            }
        }
        Ok(changed)
    }

    /// Result timelines copy only between existing encounters of one kind, so
    /// a stale or mistyped identity never leaves timelines without an owner.
    pub(super) fn require_same_kind_encounters(
        &self,
        source: &StableId,
        target: &StableId,
    ) -> Result<(), SessionError> {
        let simple = |id: &StableId| {
            self.snapshot
                .simple_encounters
                .iter()
                .any(|row| &row.identity == id)
        };
        let complex = |id: &StableId| {
            self.snapshot
                .complex_encounters
                .iter()
                .any(|row| &row.identity == id)
        };
        if simple(source) {
            return if simple(target) {
                Ok(())
            } else {
                Err(SessionError::SimpleEncounterNotFound(target.clone()))
            };
        }
        if !complex(source) {
            return Err(SessionError::ComplexEncounterNotFound(source.clone()));
        }
        if !complex(target) {
            return Err(SessionError::ComplexEncounterNotFound(target.clone()));
        }
        Ok(())
    }

    /// Copies each `<source>:result:k` timeline to `<target>:result:k`; target
    /// results the source does not have lose their timeline, so the copy runs
    /// the same steps. Returns the target owners that changed.
    pub(super) fn copy_result_timelines(
        &mut self,
        source: &StableId,
        target: &StableId,
    ) -> Vec<StableId> {
        let owner = |encounter: &StableId, result: usize| {
            StableId(format!("{}:result:{result}", encounter.0))
        };
        let mut changed = Vec::new();
        for result in 0..4 {
            let source_owner = owner(source, result);
            let target_owner = owner(target, result);
            let copy = self
                .snapshot
                .enhanced_timelines
                .iter()
                .find(|item| item.owner_id == source_owner)
                .cloned();
            let had_target = self
                .snapshot
                .enhanced_timelines
                .iter()
                .any(|item| item.owner_id == target_owner);
            self.snapshot
                .enhanced_timelines
                .retain(|item| item.owner_id != target_owner);
            if let Some(mut copy) = copy {
                copy.owner_id = target_owner.clone();
                self.snapshot.enhanced_timelines.push(copy);
                changed.push(target_owner);
            } else if had_target {
                changed.push(target_owner);
            }
        }
        if !changed.is_empty() {
            self.snapshot.normalize();
        }
        changed
    }

    /// Stores `effect` and, in the same step, creates `new_actions` for the hooks
    /// it binds, so one Undo removes both. With `create`, an ID that already names
    /// an effect is rejected rather than replaced. Every check runs before any
    /// change.
    pub(super) fn upsert_status_effect(
        &mut self,
        mut effect: StatusEffectRecord,
        create: bool,
        new_actions: Vec<ScenarioActionRecord>,
    ) -> Result<Vec<StableId>, SessionError> {
        self.require_rebuilt_enhanced("Status Effects")?;
        if create
            && self
                .snapshot
                .status_effects
                .iter()
                .any(|item| item.id == effect.id)
        {
            return Err(SessionError::InvalidSafeAction(format!(
                "Another status effect already uses the ID '{}'.",
                effect.id.0
            )));
        }
        for (index, action) in new_actions.iter().enumerate() {
            self.check_new_scenario_action(action, true)?;
            if new_actions[..index]
                .iter()
                .any(|other| other.id == action.id)
            {
                return Err(SessionError::InvalidSafeAction(format!(
                    "Two new Scenario Actions use the ID '{}'.",
                    action.id.0
                )));
            }
            // New actions exist only to serve this effect's hooks; an unbound one would be an
            // orphan the author never saw.
            if !effect.hooks.values().any(|bound| *bound == action.id) {
                return Err(SessionError::InvalidSafeAction(format!(
                    "The new Scenario Action '{}' is not bound to any hook of this effect.",
                    action.id.0
                )));
            }
            // A status-effect hook runs only rule-modifier actions.
            if !action
                .allowed_contexts
                .contains(&crate::model::SafeActionContext::RuleModifier)
            {
                return Err(SessionError::InvalidSafeAction(format!(
                    "The new Scenario Action '{}' must allow the rule-modifier context to run from a status-effect hook.",
                    action.id.0
                )));
            }
        }
        // Identity and name must hold before storing; other field issues stay
        // visible as diagnostics so imported or partly authored effects remain editable.
        let identity_issue = effect
            .field_issues(&self.snapshot.project_id)
            .into_iter()
            .find(|issue| matches!(issue.field.first(), Some(FieldSegment::Key(key)) if key == "id" || key == "name"));
        if let Some(issue) = identity_issue {
            return Err(SessionError::InvalidSafeAction(issue.message));
        }
        if effect.kind != StatusEffectKind::Form {
            effect.form_overlay = None;
        }
        let mut changed = vec![StableId(format!("status-effect:{}", effect.id.0))];
        let exists = self
            .snapshot
            .status_effects
            .iter()
            .any(|item| item.id == effect.id);
        if !exists && self.snapshot.status_effects.len() >= MAX_STATUS_EFFECTS {
            return Err(SessionError::InvalidSafeAction(format!(
                "Cannot exceed {MAX_STATUS_EFFECTS} Status Effects per scenario."
            )));
        }
        for action in new_actions {
            changed.push(StableId(format!("scenario-action:{}", action.id.0)));
            self.snapshot.scenario_actions.push(action);
        }
        if let Some(existing) = self
            .snapshot
            .status_effects
            .iter_mut()
            .find(|item| item.id == effect.id)
        {
            *existing = effect;
        } else {
            self.snapshot.status_effects.push(effect);
        }
        self.snapshot.normalize();
        Ok(changed)
    }

    pub(super) fn delete_status_effect(
        &mut self,
        id: StableId,
    ) -> Result<Vec<StableId>, SessionError> {
        let before = self.snapshot.status_effects.len();
        self.snapshot.status_effects.retain(|item| item.id != id);
        if self.snapshot.status_effects.len() == before {
            return Err(SessionError::SafeActionNotFound(StableId(format!(
                "status-effect:{}",
                id.0
            ))));
        }
        Ok(vec![StableId(format!("status-effect:{}", id.0))])
    }

    pub(super) fn set_record_script_hooks(
        &mut self,
        owner_kind: RecordHookOwnerKind,
        owner_id: StableId,
        mut hooks: BTreeMap<String, StableId>,
    ) -> Result<Vec<StableId>, SessionError> {
        self.require_rebuilt_enhanced("Record Script Hooks")?;
        if owner_id.0.trim().is_empty() {
            return Err(SessionError::InvalidSafeAction(
                "Record Script Hooks require a non-empty record identity.".into(),
            ));
        }
        hooks.retain(|_, action_id| !action_id.0.trim().is_empty());
        let allowed = owner_kind.allowed_hook_keys();
        for key in hooks.keys() {
            if !allowed.contains(&key.as_str()) {
                return Err(SessionError::InvalidSafeAction(format!(
                    "{} scriptHooks does not support hook key '{key}'.",
                    owner_kind.as_str()
                )));
            }
        }
        self.snapshot
            .record_script_hooks
            .retain(|entry| !(entry.owner_kind == owner_kind && entry.owner_id == owner_id));
        if !hooks.is_empty() {
            self.snapshot.record_script_hooks.push(RecordScriptHooks {
                owner_kind,
                owner_id: owner_id.clone(),
                hooks,
            });
        }
        self.snapshot.normalize();
        Ok(vec![owner_id])
    }

    fn require_rebuilt_enhanced(&self, feature: &str) -> Result<(), SessionError> {
        if self.snapshot.authoring_target != AuthoringTarget::RebuiltEnhanced {
            return Err(SessionError::InvalidSafeAction(format!(
                "{feature} require the Rebuilt Enhanced authoring target. Switch authoring target first."
            )));
        }
        Ok(())
    }
}
