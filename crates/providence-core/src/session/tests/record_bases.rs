//! A record draft's base refuses another client's later edit instead of replacing it.
use crate::model::{NativeRecordId, ProjectSnapshot, StableId};
use crate::session::{
    EditorCommand, EditorSession, ExpectedRevisionCommand, PersistedSessionState, Revision,
    SessionError,
};

fn two_messages() -> EditorSession {
    let mut session = EditorSession::new(ProjectSnapshot::new_authored(StableId("bases".into())));
    for id in [1, 2] {
        run(&mut session, create(id));
    }
    session
}

fn create(id: u32) -> EditorCommand {
    EditorCommand::CreateMessage {
        native_id: NativeRecordId(id),
        text: format!("message {id}"),
    }
}

fn edit(id: u32, text: &str) -> EditorCommand {
    EditorCommand::UpdateMessageText {
        identity: StableId(format!("message:{id}")),
        text: text.into(),
    }
}

fn at_current(
    session: &EditorSession,
    command: EditorCommand,
) -> ExpectedRevisionCommand<EditorCommand> {
    ExpectedRevisionCommand {
        expected_revision: session.revision(),
        command,
    }
}

fn run(session: &mut EditorSession, command: EditorCommand) {
    let request = at_current(session, command);
    session.execute(request).unwrap();
}

fn text(session: &EditorSession, id: u32) -> String {
    session
        .snapshot()
        .messages
        .iter()
        .find(|message| message.identity.0 == format!("message:{id}"))
        .map(|message| message.text.clone())
        .unwrap()
}

#[test]
fn a_record_changed_after_its_base_is_refused_without_any_effect() {
    let mut session = two_messages();
    let base = session.revision();
    run(&mut session, edit(1, "another client"));
    let (revision, snapshot) = (session.revision(), session.snapshot().clone());
    let undo = session.undo_history().len();

    let request = at_current(&session, edit(1, "stale draft"));
    let error = session.execute_from_base(request, base).unwrap_err();

    assert_eq!(
        error,
        SessionError::RecordBaseChanged {
            record_id: StableId("message:1".into())
        }
    );
    let text_line = error.to_string();
    let (code, message) = text_line.split_once('\n').unwrap();
    assert_eq!(code, "record-base-changed:message:1");
    assert!(!message.contains("message:1"), "{message}");
    assert_eq!(session.revision(), revision);
    assert_eq!(session.snapshot(), &snapshot);
    assert_eq!(session.undo_history().len(), undo);
    assert_eq!(text(&session, 1), "another client");
}

#[test]
fn an_unchanged_record_applies_from_an_older_base() {
    let mut session = two_messages();
    let base = session.revision();
    run(&mut session, edit(2, "another client"));

    let request = at_current(&session, edit(1, "draft"));
    let projection = session.execute_from_base(request, base).unwrap();

    assert_eq!(projection.changed_entities, [StableId("message:1".into())]);
    assert_eq!(text(&session, 1), "draft");
    assert_eq!(text(&session, 2), "another client");
    let again = at_current(&session, edit(1, "again"));
    let current = session.revision();
    session.execute_from_base(again, current).unwrap();
    assert_eq!(text(&session, 1), "again");
}

#[test]
fn undo_by_another_client_changes_the_records_it_restores() {
    let mut session = two_messages();
    run(&mut session, edit(1, "first"));
    let base = session.revision();
    run(&mut session, EditorCommand::Undo);

    let request = at_current(&session, edit(1, "draft"));
    assert!(matches!(
        session.execute_from_base(request, base),
        Err(SessionError::RecordBaseChanged { .. })
    ));
}

#[test]
fn changes_since_name_bounded_entities_and_admit_unknown_history() {
    let mut session = two_messages();
    let base = session.revision();
    run(&mut session, edit(2, "another client"));

    let changes = session.record_changes_since(base);
    assert!(changes.complete && !changes.truncated);
    assert_eq!(changes.changed_entities, [StableId("message:2".into())]);
    assert_eq!(changes.revision, session.revision());
    assert!(
        session
            .record_changes_since(session.revision())
            .changed_entities
            .is_empty()
    );

    let reopened = EditorSession::from_persisted_state(PersistedSessionState {
        snapshot: session.snapshot().clone(),
        revision: session.revision(),
        undo: Vec::new(),
        redo: Vec::new(),
    });
    assert!(!reopened.record_changes_since(base).complete);
    let mut reopened = reopened;
    let request = at_current(&reopened, edit(1, "older than this session"));
    assert!(matches!(
        reopened.execute_from_base(request, base),
        Err(SessionError::RecordBaseChanged { .. })
    ));
}

#[test]
fn staged_steps_check_live_changes_but_not_their_own() {
    let mut live = two_messages();
    let base = live.revision();
    let mut stage = live.begin_authoring_stage(base).unwrap();
    for text in ["one", "two"] {
        let request = at_current(stage.session(), edit(1, text));
        stage
            .session_mut()
            .execute_from_base(request, base)
            .unwrap();
    }
    live.commit_authoring_stage(stage).unwrap();
    assert_eq!(text(&live, 1), "two");

    let mut stage = live.begin_authoring_stage(live.revision()).unwrap();
    let request = at_current(stage.session(), edit(1, "stale"));
    assert!(matches!(
        stage.session_mut().execute_from_base(request, base),
        Err(SessionError::RecordBaseChanged { .. })
    ));
}

#[test]
fn a_draft_sent_from_its_base_applies_after_another_record_changed() {
    let mut session = two_messages();
    let base = session.revision();
    run(&mut session, edit(2, "another client"));

    let request = ExpectedRevisionCommand {
        expected_revision: base,
        command: edit(1, "draft"),
    };
    let projection = session.execute_from_base(request, base).unwrap();

    assert_eq!(projection.revision, session.revision());
    assert_eq!(text(&session, 1), "draft");
    assert_eq!(text(&session, 2), "another client");
}

#[test]
fn an_older_expected_revision_still_needs_a_base_and_its_records_unchanged() {
    let mut session = two_messages();
    let base = session.revision();
    run(&mut session, edit(1, "another client"));
    let older = |command| ExpectedRevisionCommand {
        expected_revision: base,
        command,
    };

    assert!(matches!(
        session.execute(older(edit(2, "no base"))),
        Err(SessionError::RevisionConflict { .. })
    ));
    assert!(matches!(
        session.execute_from_base(older(edit(1, "stale")), base),
        Err(SessionError::RecordBaseChanged { .. })
    ));
    assert!(matches!(
        session.execute_from_base(older(EditorCommand::Undo), base),
        Err(SessionError::RevisionConflict { .. })
    ));
    let newer_than_expected = Revision(base.0 + 1);
    assert!(matches!(
        session.execute_from_base(older(edit(2, "base after expected")), newer_than_expected),
        Err(SessionError::RevisionConflict { .. })
    ));
    assert_eq!(text(&session, 1), "another client");
    assert_eq!(text(&session, 2), "message 2");
}
