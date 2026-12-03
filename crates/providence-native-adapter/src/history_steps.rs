//! Names shared history steps and carries the requesting client to Undo/Redo.
//! Labels and client identity are local history metadata; navigation itself,
//! and its refusal of another client's step, belongs to the core session.
use providence_core::model::StableId;
use providence_core::session::{
    EditorSession, HistoryAttribution, HistoryClient, HistoryDirection, HistoryNavigation,
    Revision, SessionError, history_subject, history_title_words,
};
use serde_json::{Value, json};

/// Request parameter carrying the identified client into history routes.
pub(crate) const REQUESTER_PARAM: &str = "_historyRequester";
const CONFIRMATION_REQUIRED: &str = "history-confirmation-required";
const MAX_CHANGE_SET_LABEL_CHARS: usize = 120;

/// A standalone adapter serves exactly one client for its process lifetime,
/// so its edits belong to a fresh identity that a later process cannot claim.
pub(crate) fn local_attribution() -> HistoryAttribution {
    let identity = format!(
        "local:{}",
        &providence_session_client::new_operation_id()[..16]
    );
    HistoryAttribution {
        operation_id: String::new(),
        client_kind: "native".into(),
        label: String::new(),
        client_id: identity.clone(),
        session_id: identity,
    }
}

/// "Apply Action Point 2" for one numbered record; otherwise the method's
/// subject, counting the records it changed.
pub(crate) fn command_label(method: &str, changed: &[StableId]) -> String {
    let verb = method_verb(method);
    if let Some(subject) = history_subject(changed) {
        return format!("{verb} {subject}");
    }
    let noun = history_title_words(method.split('.').next().unwrap_or(method));
    match changed.len() {
        0 | 1 => format!("{verb} {noun}"),
        count => format!("{verb} {noun} ({count} changes)"),
    }
}

fn method_verb(method: &str) -> String {
    let action = method.rsplit('.').next().unwrap_or(method);
    match action.split('-').next().unwrap_or(action) {
        "commit" | "accept" => "Apply".into(),
        "upsert" => "Update".into(),
        "allocate" => "Create".into(),
        "" => "Edit".into(),
        verb => history_title_words(verb),
    }
}

/// The assistant's own summary when it supplied one, or the kinds of edit it
/// staged; always marked as an MCP change and counting its steps.
pub(crate) fn change_set_label(params: &Value, steps: &[Value]) -> Result<String, String> {
    let summary = match params.get("label") {
        None | Some(Value::Null) => staged_kinds(steps),
        Some(Value::String(label)) => {
            let label = label.split_whitespace().collect::<Vec<_>>().join(" ");
            if label.is_empty() || label.chars().count() > MAX_CHANGE_SET_LABEL_CHARS {
                return Err(format!(
                    "change-set label must be 1 through {MAX_CHANGE_SET_LABEL_CHARS} characters"
                ));
            }
            label
        }
        Some(_) => return Err("change-set label must be a string".into()),
    };
    Ok(match steps.len() {
        1 => format!("MCP: {summary}"),
        count => format!("MCP: {summary} ({count} changes)"),
    })
}

fn staged_kinds(steps: &[Value]) -> String {
    let mut kinds = Vec::<String>::new();
    for step in steps {
        let kind = step["tool"]
            .as_str()
            .and_then(providence_session_client::capabilities::find)
            .map_or_else(
                || "Edit".into(),
                |capability| command_label(capability.method, &[]),
            );
        if !kinds.contains(&kind) {
            kinds.push(kind);
        }
    }
    match kinds.as_slice() {
        [] => "Scenario edits".into(),
        [one] => one.clone(),
        [first, second] => format!("{first}, {second}"),
        [first, second, ..] => format!("{first}, {second} and more"),
    }
}

/// Adds the next Undo and Redo steps, described for the requesting client,
/// to any projection that reports history availability.
pub(crate) fn annotate(
    result: &mut Value,
    session: &EditorSession,
    requester: Option<&HistoryClient>,
) {
    if let Some(projection) = result.as_object_mut()
        && projection.contains_key("canUndo")
    {
        projection.insert(
            "undoStep".into(),
            step(session, HistoryDirection::Undo, requester),
        );
        projection.insert(
            "redoStep".into(),
            step(session, HistoryDirection::Redo, requester),
        );
    }
}

fn step(
    session: &EditorSession,
    direction: HistoryDirection,
    requester: Option<&HistoryClient>,
) -> Value {
    json!(session.next_history_step(direction, requester))
}

/// Runs Undo or Redo for the client named by the route's requester, and
/// reports the step it applied as `historyStep`.
pub(crate) fn navigate(
    session: &mut EditorSession,
    params: &Value,
    direction: HistoryDirection,
) -> Result<Value, String> {
    let requester = params
        .get(REQUESTER_PARAM)
        .map(|raw| serde_json::from_value::<HistoryClient>(raw.clone()))
        .transpose()
        .map_err(|error| format!("invalid history requester: {error}"))?;
    let confirm_other_client = match params.get("confirmOtherClient") {
        None => false,
        Some(value) => value
            .as_bool()
            .ok_or("confirmOtherClient must be a boolean")?,
    };
    let expected_revision = Revision(crate::request_params::required_u64(
        params,
        "expectedRevision",
    )?);
    let applied = session.next_history_step(direction, requester.as_ref());
    let projection = session
        .navigate_history(HistoryNavigation {
            expected_revision,
            direction,
            requester: requester.as_ref(),
            confirm_other_client,
        })
        .map_err(refusal)?;
    let mut result = serde_json::to_value(projection).map_err(|error| error.to_string())?;
    result["historyStep"] = json!(applied);
    Ok(result)
}

/// Encodes a confirmation refusal so the dispatcher can return its step as
/// structured `errorDetail`; other errors keep their text.
fn refusal(error: SessionError) -> String {
    match &error {
        SessionError::HistoryConfirmationRequired(step) => format!(
            "{CONFIRMATION_REQUIRED}:{}\n{error}",
            json!({"code": CONFIRMATION_REQUIRED, "step": step})
        ),
        _ => error.to_string(),
    }
}

pub(crate) fn refusal_detail(error: String) -> (String, Option<Value>) {
    let parsed = error
        .strip_prefix(CONFIRMATION_REQUIRED)
        .and_then(|rest| rest.strip_prefix(':'))
        .and_then(|rest| rest.split_once('\n'))
        .and_then(|(detail, text)| Some((serde_json::from_str::<Value>(detail).ok()?, text)));
    match parsed {
        Some((detail, text)) => (text.to_owned(), Some(detail)),
        None => (error, None),
    }
}

/// Undo or Redo parameters that confirm reverting another session's step,
/// as a test does after reopening a project in a new adapter.
#[cfg(test)]
pub(crate) fn confirmed(expected_revision: u64) -> Value {
    json!({"expectedRevision": expected_revision, "confirmOtherClient": true})
}

#[cfg(test)]
mod tests;
