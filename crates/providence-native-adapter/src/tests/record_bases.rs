//! Record drafts that name their base refuse another client's later change.
use crate::Request;
use crate::catalogs::CatalogViews;
use crate::demo::demo_snapshot;
use crate::validation_jobs;
use providence_core::session::EditorSession;
use serde_json::{Value, json};

fn send(session: &mut EditorSession, method: &str, params: Value) -> crate::Response {
    crate::dispatch(
        session,
        None,
        CatalogViews::default(),
        None,
        &mut validation_jobs::Jobs::default(),
        Request {
            id: 1,
            method: method.into(),
            params,
        },
    )
}

fn update(
    session: &mut EditorSession,
    identity: &str,
    text: &str,
    base: Option<u64>,
) -> crate::Response {
    let mut params =
        json!({"expectedRevision": session.revision().0, "identity": identity, "text": text});
    if let Some(base) = base {
        params["baseRevision"] = json!(base);
    }
    send(session, "message.update", params)
}

fn text(session: &EditorSession, identity: &str) -> String {
    let message = session
        .snapshot()
        .messages
        .iter()
        .find(|message| message.identity.0 == identity);
    message.unwrap().text.clone()
}

#[test]
fn a_draft_from_before_another_clients_edit_is_refused_with_structured_detail() {
    let mut session = EditorSession::new(demo_snapshot());
    assert!(update(&mut session, "message:12", "another client", None).ok);
    let snapshot = session.snapshot().clone();

    let refused = update(&mut session, "message:12", "stale draft", Some(0));

    assert!(!refused.ok);
    assert_eq!(
        refused.error_detail,
        Some(json!({"code": "record-base-changed", "recordId": "message:12"}))
    );
    let error = refused.error.unwrap();
    assert!(
        error.starts_with("This record was changed by another client"),
        "{error}"
    );
    assert!(!error.contains("message:12"), "{error}");
    assert_eq!(session.revision().0, 1);
    assert_eq!(session.snapshot(), &snapshot);
}

#[test]
fn a_current_base_and_an_untouched_record_both_apply() {
    let mut session = EditorSession::new(demo_snapshot());
    assert!(update(&mut session, "message:103", "another client", None).ok);

    let untouched = update(&mut session, "message:12", "draft from revision 0", Some(0));
    assert!(untouched.ok, "{:?}", untouched.error);
    let current = update(
        &mut session,
        "message:103",
        "draft from revision 1",
        Some(1),
    );
    assert!(current.ok, "{:?}", current.error);
    assert_eq!(text(&session, "message:12"), "draft from revision 0");
    assert_eq!(text(&session, "message:103"), "draft from revision 1");
}

#[test]
fn a_base_newer_than_the_expected_revision_is_invalid_input() {
    let mut session = EditorSession::new(demo_snapshot());
    let refused = update(&mut session, "message:12", "future", Some(4));
    assert!(refused.error.unwrap().starts_with("invalid-input:"));
    assert_eq!(session.revision().0, 0);
}

#[test]
fn changes_since_a_revision_name_the_changed_records() {
    let mut session = EditorSession::new(demo_snapshot());
    assert!(update(&mut session, "message:103", "another client", None).ok);

    let changes = send(
        &mut session,
        "record.changes-since",
        json!({"sinceRevision": 0}),
    );
    let changes = changes.result.unwrap();
    assert_eq!(changes["changedEntities"], json!(["message:103"]));
    assert_eq!(changes["complete"], true);
    assert_eq!(changes["revision"], 1);
    let none = send(
        &mut session,
        "record.changes-since",
        json!({"sinceRevision": 1}),
    );
    assert_eq!(none.result.unwrap()["changedEntities"], json!([]));
}
