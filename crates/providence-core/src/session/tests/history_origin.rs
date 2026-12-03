use super::*;
use crate::session::{
    ChangeProjection, HistoryAttribution, HistoryClient, HistoryDirection, HistoryNavigation,
    HistoryOrigin, history_subject,
};

fn client(client_id: &str, session_id: &str) -> HistoryClient {
    HistoryClient {
        client_id: client_id.into(),
        session_id: session_id.into(),
    }
}

fn edit_as(session: &mut EditorSession, text: &str, author: &HistoryClient, label: &str) {
    session
        .execute_attributed(
            ExpectedRevisionCommand {
                expected_revision: session.revision(),
                command: EditorCommand::UpdateMessageText {
                    identity: StableId("message:1".into()),
                    text: text.into(),
                },
            },
            HistoryAttribution {
                operation_id: format!("edit-{text}"),
                client_kind: "mcp".into(),
                label: label.into(),
                client_id: author.client_id.clone(),
                session_id: author.session_id.clone(),
            },
        )
        .expect("attributed edit");
}

fn navigate(
    session: &mut EditorSession,
    direction: HistoryDirection,
    requester: &HistoryClient,
    confirm_other_client: bool,
) -> Result<ChangeProjection, SessionError> {
    session.navigate_history(HistoryNavigation {
        expected_revision: session.revision(),
        direction,
        requester: Some(requester),
        confirm_other_client,
    })
}

#[test]
fn another_clients_step_is_refused_unchanged_until_confirmed() {
    let assistant = client("mcp:one", "host-a");
    let editor = client("native:editor", "host-a");
    let mut session = EditorSession::new(sample_snapshot());
    edit_as(
        &mut session,
        "Assistant text",
        &assistant,
        "MCP: build scripts (12 changes)",
    );
    let before = session.persisted_state();

    let refused = navigate(&mut session, HistoryDirection::Undo, &editor, false)
        .expect_err("another client's step needs confirmation");
    let SessionError::HistoryConfirmationRequired(step) = &refused else {
        panic!("unexpected refusal {refused:?}");
    };
    assert_eq!(step.origin, HistoryOrigin::OtherClient);
    assert!(!step.own);
    assert_eq!(step.client_kind.as_deref(), Some("mcp"));
    assert_eq!(
        step.confirmation_question(),
        "Undo 'MCP: build scripts (12 changes)' made by another client?"
    );
    assert!(
        refused
            .to_string()
            .starts_with("history-confirmation-required:")
    );
    assert_eq!(
        session.persisted_state(),
        before,
        "a refusal must not move history"
    );

    let undone = navigate(&mut session, HistoryDirection::Undo, &editor, true).expect("confirmed");
    assert_eq!(undone.revision, Revision(2));
    assert_eq!(session.snapshot(), &before.undo[0].snapshot);
    // Redo re-applies the assistant's step, so it still names its author.
    let redo = session
        .next_history_step(HistoryDirection::Redo, Some(&editor))
        .expect("redo step");
    assert_eq!(redo.origin, HistoryOrigin::OtherClient);
    assert!(matches!(
        navigate(&mut session, HistoryDirection::Redo, &editor, false),
        Err(SessionError::HistoryConfirmationRequired(_))
    ));
    assert!(navigate(&mut session, HistoryDirection::Redo, &assistant, false).is_ok());
}

#[test]
fn own_steps_move_without_confirmation_and_keep_their_label() {
    let editor = client("native:editor", "host-a");
    let mut session = EditorSession::new(sample_snapshot());
    edit_as(&mut session, "Editor text", &editor, "Apply Message 1");
    let step = session
        .next_history_step(HistoryDirection::Undo, Some(&editor))
        .expect("undo step");
    assert!(step.own && step.origin == HistoryOrigin::ThisClient);
    assert_eq!(step.label, "Apply Message 1");
    navigate(&mut session, HistoryDirection::Undo, &editor, false).expect("own undo");
    navigate(&mut session, HistoryDirection::Redo, &editor, false).expect("own redo");
}

#[test]
fn earlier_sessions_and_unidentified_callers_must_confirm() {
    let earlier = client("native:old-editor", "host-a");
    let reopened = client("native:new-editor", "host-b");
    let mut session = EditorSession::new(sample_snapshot());
    edit_as(&mut session, "Earlier text", &earlier, "Apply Message 1");
    let restored = EditorSession::from_persisted_state(session.persisted_state());
    let step = restored
        .next_history_step(HistoryDirection::Undo, Some(&reopened))
        .expect("persisted step");
    assert_eq!(step.origin, HistoryOrigin::EarlierSession);
    assert_eq!(
        step.confirmation_question(),
        "Undo 'Apply Message 1' made in an earlier session?"
    );

    // A caller that names no client cannot silently revert attributed work.
    let revision = session.revision();
    assert!(matches!(
        session.execute(ExpectedRevisionCommand {
            expected_revision: revision,
            command: EditorCommand::Undo,
        }),
        Err(SessionError::HistoryConfirmationRequired(_))
    ));
    assert_eq!(session.revision(), revision);
}

#[test]
fn unattributed_history_is_labelled_from_its_records() {
    let mut session = EditorSession::new(sample_snapshot());
    session
        .execute(ExpectedRevisionCommand {
            expected_revision: Revision(0),
            command: EditorCommand::UpdateMessageText {
                identity: StableId("message:1".into()),
                text: "Unattributed".into(),
            },
        })
        .expect("edit");
    let anonymous = session
        .next_history_step(HistoryDirection::Undo, None)
        .expect("step");
    assert!(anonymous.own);
    assert_eq!(anonymous.label, "Change Message 1");
    let identified = session
        .next_history_step(
            HistoryDirection::Undo,
            Some(&client("native:editor", "host")),
        )
        .expect("step");
    assert_eq!(identified.origin, HistoryOrigin::EarlierSession);
    assert_eq!(
        history_subject(&[StableId("action-point:land:0:2".into())]).as_deref(),
        Some("Action Point 2")
    );
    assert_eq!(history_subject(&[StableId("project".into())]), None);
    assert!(
        session
            .next_history_step(HistoryDirection::Redo, None)
            .is_none()
    );
}
