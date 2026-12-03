use super::*;

fn edit(revision: u64) -> ExpectedRevisionCommand<EditorCommand> {
    ExpectedRevisionCommand {
        expected_revision: Revision(revision),
        command: EditorCommand::UpdateMessageText {
            identity: StableId("message:1".into()),
            text: "Changed".into(),
        },
    }
}

#[test]
fn locked_session_rejects_every_change_and_keeps_truth_and_revision() {
    let mut session = EditorSession::new(sample_snapshot());
    session.execute(edit(0)).expect("edit before the lock");
    let truth = session.snapshot().clone();
    session.lock_read_only();

    assert!(session.is_read_only());
    assert!(matches!(
        session.execute(edit(1)),
        Err(SessionError::ReadOnly)
    ));
    // History steps are changes too, and a stale revision must not mask the lock.
    for command in [EditorCommand::Undo, EditorCommand::Redo] {
        for revision in [0, 1] {
            assert!(matches!(
                session.execute(ExpectedRevisionCommand {
                    expected_revision: Revision(revision),
                    command: command.clone(),
                }),
                Err(SessionError::ReadOnly)
            ));
        }
    }
    assert!(matches!(
        session.begin_authoring_stage(Revision(1)),
        Err(SessionError::ReadOnly)
    ));
    assert!(matches!(
        session.commit_classic_scenario_import(Revision(1), truth.clone()),
        Err(SessionError::ReadOnly)
    ));
    assert_eq!(session.revision(), Revision(1));
    assert_eq!(session.snapshot(), &truth);
    assert!(session.can_undo());
}

#[test]
fn clone_of_a_locked_session_stays_locked_and_fresh_sessions_are_writable() {
    let mut session = EditorSession::new(sample_snapshot());
    assert!(!session.is_read_only());
    session.lock_read_only();
    let mut copy = session.clone();
    assert!(matches!(copy.execute(edit(0)), Err(SessionError::ReadOnly)));
    let mut reopened = EditorSession::from_persisted_state(session.persisted_state());
    reopened
        .execute(edit(0))
        .expect("the lock is never persisted");
}

#[test]
fn read_only_rejection_names_the_view() {
    assert_eq!(
        SessionError::ReadOnly.to_string(),
        "read-only: this scenario is open for viewing and cannot be changed"
    );
}
