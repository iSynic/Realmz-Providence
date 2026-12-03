//! Record drafts prove they were opened from current truth.
//!
//! Every client shares one session, and `expectedRevision` only orders whole
//! commands: a draft opened before another client's edit would otherwise
//! replace that edit as soon as its sender caught up with the revision. A
//! draft therefore names its base, the revision it was read at, and a command
//! carrying one is refused when any entity it writes changed after that base.
//! The check follows the command's own changed entities, so every record
//! family is covered by the shared apply path, and unrelated changes elsewhere
//! never refuse it. For the same reason a command with a base may name an
//! older `expectedRevision`: the base check, not whole-session ordering,
//! decides whether its records are current, so another client's edit to a
//! different record does not block it.
//!
//! The revisions are session bookkeeping, not portable truth. A reopened or
//! wholly replaced session knows nothing before its starting revision, so an
//! older base is refused rather than trusted.
use super::*;
use std::collections::BTreeMap;

#[derive(Debug, Clone)]
pub(super) struct EntityRevisions {
    floor: Revision,
    changed: BTreeMap<StableId, Revision>,
}

impl EntityRevisions {
    pub(super) fn starting_at(revision: Revision) -> Self {
        Self {
            floor: revision,
            changed: BTreeMap::new(),
        }
    }

    pub(super) fn record(&mut self, entities: &[StableId], revision: Revision) {
        for entity in entities {
            self.changed.insert(entity.clone(), revision);
        }
    }

    /// The whole project was replaced: nothing before `revision` is known.
    pub(super) fn reset(&mut self, revision: Revision) {
        *self = Self::starting_at(revision);
    }

    fn changed_after(&self, entity: &StableId, base: Revision) -> bool {
        base < self.floor || self.changed.get(entity).is_some_and(|at| *at > base)
    }
}

/// Entities changed after a revision, for a client deciding whether the record
/// it shows is current. `complete` is false when the session cannot know, and
/// the client must then treat every open record as changed.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordChanges {
    pub since_revision: Revision,
    pub revision: Revision,
    pub complete: bool,
    pub changed_entities: Vec<StableId>,
    pub changed_entities_total: usize,
    pub truncated: bool,
}

impl EditorSession {
    /// Executes a record command whose draft was read at `base`. Undo and Redo
    /// are not record drafts and ignore it.
    pub fn execute_from_base(
        &mut self,
        request: ExpectedRevisionCommand<EditorCommand>,
        base: Revision,
    ) -> Result<ChangeProjection, SessionError> {
        self.with_command_base(base, |session| session.execute(request))
    }

    pub fn execute_attributed_from_base(
        &mut self,
        request: ExpectedRevisionCommand<EditorCommand>,
        base: Revision,
        attribution: HistoryAttribution,
    ) -> Result<ChangeProjection, SessionError> {
        self.with_command_base(base, |session| {
            session.execute_attributed(request, attribution)
        })
    }

    pub fn record_changes_since(&self, since: Revision) -> RecordChanges {
        let complete = since >= self.entity_revisions.floor;
        let mut changed: Vec<_> = self
            .entity_revisions
            .changed
            .iter()
            .filter(|(_, at)| **at > since)
            .map(|(entity, _)| entity.clone())
            .collect();
        let total = changed.len();
        changed.truncate(CHANGE_PROJECTION_LIMIT);
        RecordChanges {
            since_revision: since,
            revision: self.revision,
            complete,
            changed_entities: changed,
            changed_entities_total: total,
            truncated: total > CHANGE_PROJECTION_LIMIT,
        }
    }

    /// A command without a base must name the current revision. One with a
    /// base may name any revision from its base up to the current one; its
    /// changed entities are then checked against that base. Undo and Redo
    /// replay whole history entries and always need the current revision.
    pub(super) fn admits_expected_revision(
        &self,
        request: &ExpectedRevisionCommand<EditorCommand>,
    ) -> bool {
        let expected = request.expected_revision;
        if expected == self.revision {
            return true;
        }
        let history = matches!(request.command, EditorCommand::Undo | EditorCommand::Redo);
        match self.command_base {
            Some(base) if !history => base <= expected && expected < self.revision,
            _ => false,
        }
    }

    /// Called with a command's changed entities before it is committed; the
    /// caller restores the prior truth when this refuses.
    pub(super) fn require_unchanged_base(&self, changed: &[StableId]) -> Result<(), SessionError> {
        let Some(base) = self.command_base else {
            return Ok(());
        };
        match changed
            .iter()
            .find(|entity| self.entity_revisions.changed_after(entity, base))
        {
            Some(entity) => Err(SessionError::RecordBaseChanged {
                record_id: entity.clone(),
            }),
            None => Ok(()),
        }
    }

    fn with_command_base(
        &mut self,
        base: Revision,
        run: impl FnOnce(&mut Self) -> Result<ChangeProjection, SessionError>,
    ) -> Result<ChangeProjection, SessionError> {
        let previous = self.command_base.replace(base);
        let result = run(self);
        self.command_base = previous;
        result
    }
}
