//! Shared history crosses clients and survives reopen, so navigation names its
//! next step and refuses to revert a step this client did not make unless the
//! caller confirms it. The client identity is local history metadata; it never
//! enters the portable snapshot.
use super::*;

/// The client asking to navigate. `client_id` lives as long as that client
/// (an editor process, or one assistant connection); `session_id` names the
/// host run it is attached to and only words the origin of another step.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryClient {
    pub client_id: String,
    pub session_id: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum HistoryDirection {
    Undo,
    Redo,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum HistoryOrigin {
    ThisClient,
    OtherClient,
    EarlierSession,
}

/// The entry that Undo or Redo would apply next, described for one client.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryStep {
    pub direction: HistoryDirection,
    pub label: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub client_kind: Option<String>,
    pub origin: HistoryOrigin,
    /// True only when this client made the step while it was attached.
    pub own: bool,
}

pub struct HistoryNavigation<'a> {
    pub expected_revision: Revision,
    pub direction: HistoryDirection,
    pub requester: Option<&'a HistoryClient>,
    pub confirm_other_client: bool,
}

impl HistoryAttribution {
    pub fn client(&self) -> HistoryClient {
        HistoryClient {
            client_id: self.client_id.clone(),
            session_id: self.session_id.clone(),
        }
    }
}

impl EditorSession {
    pub fn next_history_step(
        &self,
        direction: HistoryDirection,
        requester: Option<&HistoryClient>,
    ) -> Option<HistoryStep> {
        let entry = match direction {
            HistoryDirection::Undo => self.undo.last(),
            HistoryDirection::Redo => self.redo.last(),
        }?;
        let origin = origin(entry.attribution.as_ref(), requester);
        Some(HistoryStep {
            direction,
            label: entry
                .attribution
                .as_ref()
                .map(|attribution| attribution.label.trim())
                .filter(|label| !label.is_empty())
                .map_or_else(|| fallback_label(&entry.changed_entities), str::to_owned),
            client_kind: entry
                .attribution
                .as_ref()
                .map(|attribution| attribution.client_kind.clone())
                .filter(|kind| !kind.is_empty()),
            origin,
            own: origin == HistoryOrigin::ThisClient,
        })
    }

    /// Undo or Redo for an identified client. A step another client or an
    /// earlier session made is refused, before any change, unless the caller
    /// confirmed it; anonymous callers may only move unattributed history.
    pub fn navigate_history(
        &mut self,
        request: HistoryNavigation<'_>,
    ) -> Result<ChangeProjection, SessionError> {
        self.require_writable()?;
        if request.expected_revision != self.revision {
            return Err(SessionError::RevisionConflict {
                expected: request.expected_revision,
                actual: self.revision,
            });
        }
        let step = self
            .next_history_step(request.direction, request.requester)
            .ok_or(match request.direction {
                HistoryDirection::Undo => SessionError::NothingToUndo,
                HistoryDirection::Redo => SessionError::NothingToRedo,
            })?;
        if !step.own && !request.confirm_other_client {
            return Err(SessionError::HistoryConfirmationRequired(Box::new(step)));
        }
        match request.direction {
            HistoryDirection::Undo => self.undo(),
            HistoryDirection::Redo => self.redo(),
        }
    }
}

fn origin(
    attribution: Option<&HistoryAttribution>,
    requester: Option<&HistoryClient>,
) -> HistoryOrigin {
    let recorded = attribution.filter(|attribution| !attribution.client_id.is_empty());
    match (recorded, requester) {
        (None, None) => HistoryOrigin::ThisClient,
        // Unidentified entries predate client attribution or came from an
        // in-process caller; an identified client cannot claim them.
        (None, Some(_)) => HistoryOrigin::EarlierSession,
        (Some(_), None) => HistoryOrigin::OtherClient,
        (Some(entry), Some(client)) if entry.client_id == client.client_id => {
            HistoryOrigin::ThisClient
        }
        (Some(entry), Some(client)) if entry.session_id != client.session_id => {
            HistoryOrigin::EarlierSession
        }
        (Some(_), Some(_)) => HistoryOrigin::OtherClient,
    }
}

/// Names a changed record the way the editor numbers it, such as
/// `action-point:land:0:2` as "Action Point 2". Several records or an
/// unnumbered identity yield `None`.
pub fn history_subject(changed: &[StableId]) -> Option<String> {
    let [identity] = changed else {
        return None;
    };
    let (kind, rest) = identity.0.split_once(':')?;
    let number = rest.rsplit(':').next()?;
    if kind.is_empty() || number.is_empty() || !number.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some(format!("{} {number}", history_title_words(kind)))
}

/// Title-cases a kebab-case vocabulary word, such as `action-point` as "Action Point".
pub fn history_title_words(kebab: &str) -> String {
    kebab
        .split(['-', '_'])
        .filter(|word| !word.is_empty())
        .map(|word| {
            let mut letters = word.chars();
            letters.next().map_or_else(String::new, |first| {
                first.to_uppercase().chain(letters).collect()
            })
        })
        .collect::<Vec<_>>()
        .join(" ")
}

fn fallback_label(changed: &[StableId]) -> String {
    match history_subject(changed) {
        Some(subject) => format!("Change {subject}"),
        None if changed.len() == 1 => "Change 1 record".into(),
        None => format!("Change {} records", changed.len()),
    }
}

impl HistoryStep {
    /// "Undo 'MCP: build scripts (12 changes)' made by another client?"
    pub fn confirmation_question(&self) -> String {
        let verb = match self.direction {
            HistoryDirection::Undo => "Undo",
            HistoryDirection::Redo => "Redo",
        };
        let origin = match self.origin {
            HistoryOrigin::ThisClient => "by this client",
            HistoryOrigin::OtherClient => "by another client",
            HistoryOrigin::EarlierSession => "in an earlier session",
        };
        format!("{verb} '{}' made {origin}?", self.label)
    }
}
