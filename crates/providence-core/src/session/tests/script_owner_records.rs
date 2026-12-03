use super::action_step_fixtures::*;
use super::*;
use crate::model::{EnhancedProgramTimeline, EnhancedTimelineStep, ScriptDescriptor};

fn timeline(owner: &str) -> EnhancedProgramTimeline {
    EnhancedProgramTimeline {
        owner_id: StableId(owner.into()),
        steps: vec![EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot: 0,
                raw_opcode: 1,
                target_native_id: 3,
            },
        }],
    }
}

fn descriptor(source: &str, text: &str) -> ScriptDescriptor {
    ScriptDescriptor {
        source: StableId(source.into()),
        text: text.into(),
    }
}

fn run(session: &mut EditorSession, revision: u64, command: EditorCommand) {
    session
        .execute(ExpectedRevisionCommand {
            expected_revision: Revision(revision),
            command,
        })
        .expect("command applies");
}

fn owns_timeline(session: &EditorSession, owner: &str) -> bool {
    session
        .snapshot()
        .enhanced_timelines
        .iter()
        .any(|timeline| timeline.owner_id.0 == owner)
}

fn descriptor_text(session: &EditorSession, source: &str) -> Option<String> {
    session
        .snapshot()
        .script_descriptors
        .iter()
        .find(|descriptor| descriptor.source.0 == source)
        .map(|descriptor| descriptor.text.clone())
}

#[test]
fn enhanced_extra_action_points_duplicate_and_delete_with_their_steps() {
    let mut snapshot = placed_snapshot();
    snapshot.extra_action_points = vec![
        crate::session::extra_action_point_commands::blank_extra_action_point(0),
        crate::session::extra_action_point_commands::blank_extra_action_point(1),
    ];
    snapshot
        .enhanced_timelines
        .push(timeline("extra-action-point:0"));
    snapshot
        .script_descriptors
        .push(descriptor("extra-action-point:0", "Ring the bell"));
    let mut session = EditorSession::new(snapshot);

    run(
        &mut session,
        0,
        EditorCommand::DuplicateExtraActionPoint {
            source: StableId("extra-action-point:0".into()),
            native_id: None,
        },
    );
    assert!(owns_timeline(&session, "extra-action-point:1"));
    assert_eq!(
        descriptor_text(&session, "extra-action-point:1").as_deref(),
        Some("Ring the bell")
    );

    run(
        &mut session,
        1,
        EditorCommand::DeleteExtraActionPoint {
            source: StableId("extra-action-point:0".into()),
        },
    );
    assert!(!owns_timeline(&session, "extra-action-point:0"));
    assert_eq!(descriptor_text(&session, "extra-action-point:0"), None);
    assert!(owns_timeline(&session, "extra-action-point:1"));

    // The deleted number is free again, and a new script there starts empty.
    run(
        &mut session,
        2,
        EditorCommand::CreateExtraActionPoint { native_id: None },
    );
    assert!(!owns_timeline(&session, "extra-action-point:0"));
    assert_eq!(
        session.snapshot().extra_action_points[0].chance_percent,
        100
    );
}

#[test]
fn an_unplaced_enhanced_action_point_keeps_its_slot() {
    let mut snapshot = placed_snapshot();
    let row = &mut snapshot.world.action_points[0];
    row.classic_door_id = 0;
    row.coordinate = None;
    row.actions.clear();
    snapshot
        .enhanced_timelines
        .push(timeline("action-point:land:0:0"));
    let session = EditorSession::new(snapshot);
    assert!(!action_point_is_reusable(
        session.snapshot(),
        &session.snapshot().world.action_points[0]
    ));
    assert_eq!(
        crate::session::action_point_records::reusable_action_point_slot(
            session.snapshot(),
            LevelType::Land,
            0
        ),
        Some(1)
    );
}

#[test]
fn clearing_an_action_point_removes_its_steps_and_duplicating_copies_them() {
    let mut snapshot = placed_snapshot();
    snapshot
        .enhanced_timelines
        .push(timeline("action-point:land:0:0"));
    let mut session = EditorSession::new(snapshot);
    run(
        &mut session,
        0,
        EditorCommand::DuplicateActionPoint {
            source: StableId("action-point:land:0:0".into()),
            coordinate: MapCoordinate { x: 4, y: 4 },
        },
    );
    assert!(owns_timeline(&session, "action-point:land:0:1"));
    run(
        &mut session,
        1,
        EditorCommand::ClearActionPoint {
            source: StableId("action-point:land:0:0".into()),
        },
    );
    assert!(!owns_timeline(&session, "action-point:land:0:0"));
    assert!(action_point_is_reusable(
        session.snapshot(),
        &session.snapshot().world.action_points[0]
    ));
}

#[test]
fn an_empty_stored_timeline_does_not_hold_a_slot() {
    let mut snapshot = placed_snapshot();
    snapshot.extra_action_points =
        vec![crate::session::extra_action_point_commands::blank_extra_action_point(0)];
    let mut empty = timeline("extra-action-point:0");
    empty.steps.clear();
    snapshot.enhanced_timelines.push(empty);
    let session = EditorSession::new(snapshot);
    assert!(
        crate::session::extra_action_point_commands::extra_action_point_is_reusable(
            session.snapshot(),
            &session.snapshot().extra_action_points[0]
        )
    );
}

// A name is authored content: a blank row that carries one keeps its slot.
#[test]
fn a_named_blank_row_holds_its_slot() {
    let mut snapshot = placed_snapshot();
    snapshot.extra_action_points =
        vec![crate::session::extra_action_point_commands::blank_extra_action_point(0)];
    snapshot
        .script_descriptors
        .push(crate::model::ScriptDescriptor {
            source: StableId("extra-action-point:0".into()),
            text: "Crown safe return".into(),
        });
    let session = EditorSession::new(snapshot);
    assert!(
        !crate::session::extra_action_point_commands::extra_action_point_is_reusable(
            session.snapshot(),
            &session.snapshot().extra_action_points[0]
        )
    );
}
