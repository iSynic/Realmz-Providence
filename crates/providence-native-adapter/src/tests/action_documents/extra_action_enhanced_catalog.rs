use super::*;
use providence_core::model::EnhancedProgramTimeline;
use providence_core::model::ScriptDescriptor;

// A blank Classic row that owns a Rebuilt Enhanced timeline is an authored
// script: it is never listed, counted, or reallocated as an unused slot.
#[test]
fn enhanced_only_extra_action_points_are_not_unused_slots() {
    let mut snapshot = demo_snapshot();
    for native_id in [41, 42] {
        let mut blank = snapshot.extra_action_points[0].clone();
        blank.identity = StableId(format!("extra-action-point:{native_id}"));
        blank.native_id = NativeRecordId(native_id);
        blank.classic_door_id = 0;
        blank.post_action_level = 0;
        blank.post_action_x = 0;
        blank.post_action_y = 0;
        blank.chance_percent = 0;
        blank.actions.clear();
        snapshot.extra_action_points.push(blank);
    }
    snapshot.enhanced_timelines.push(EnhancedProgramTimeline {
        owner_id: StableId("extra-action-point:41".into()),
        steps: Vec::new(),
    });
    snapshot.script_descriptors.push(ScriptDescriptor {
        source: StableId("extra-action-point:41".into()),
        text: "Crown safe return".into(),
    });
    let mut session = EditorSession::new(snapshot);

    let every = list(&mut session, json!({"filter": "padding"}));
    assert_eq!(every["counts"]["padding"], 1);
    assert_eq!(every["items"][0]["nativeId"], 42);

    let visible = list(&mut session, json!({"hidePadding": true}));
    assert_eq!(visible["counts"]["padding"], 1);
    assert_eq!(visible["counts"]["all"], visible["total"]);
    assert!(
        visible["items"]
            .as_array()
            .unwrap()
            .iter()
            .all(|item| item["likelyPadding"] == false)
    );
    let enhanced = visible["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["nativeId"] == 41)
        .expect("the Enhanced-only script stays listed");
    assert_eq!(enhanced["runtimeResidue"], false);
    assert_eq!(enhanced["authoredWithoutKnownCaller"], true);
    assert_eq!(enhanced["enhancedSteps"], 0);
    assert_eq!(enhanced["defaultSettings"], true);

    let named = list(&mut session, json!({"search": "crown safe"}));
    assert_eq!(named["total"], 1);
    assert_eq!(named["items"][0]["nativeId"], 41);

    dispatch_result(
        &mut session,
        "extra-action-point.create",
        json!({"expectedRevision": 0}),
    )
    .expect("create into the first free slot");
    let rows = &session.snapshot().extra_action_points;
    let enhanced_row = rows
        .iter()
        .find(|row| row.native_id == NativeRecordId(41))
        .unwrap();
    assert!(enhanced_row.actions.is_empty() && enhanced_row.classic_door_id == 0);
    assert!(
        session
            .snapshot()
            .script_descriptors
            .iter()
            .any(|descriptor| descriptor.text == "Crown safe return"),
        "creation overwrote an Enhanced-only script"
    );
    assert!(
        dispatch_result(
            &mut session,
            "extra-action-point.create",
            json!({"expectedRevision": 1, "nativeId": 41}),
        )
        .is_err(),
        "an Enhanced-only script number is not free"
    );
}

fn enhanced_session() -> EditorSession {
    let mut snapshot = demo_snapshot();
    snapshot.authoring_target = providence_core::model::AuthoringTarget::RebuiltEnhanced;
    // Extra Action Point 0 already branches to 64 with Classic step 39.
    snapshot.extra_action_points[0]
        .actions
        .push(providence_core::model::ClassicAction {
            slot: 7,
            raw_opcode: 39,
            target_native_id: 64,
        });
    EditorSession::new(snapshot)
}

/// Creates Extra Action Point `native_id` as a Timed draft's + New does and
/// returns the revision that edit produced.
fn create_point(session: &mut EditorSession, native_id: u32) -> u64 {
    let revision = session.revision().0;
    dispatch_result(
        session,
        "extra-action-point.create",
        json!({"expectedRevision": revision, "nativeId": native_id}),
    )
    .expect("create the point");
    session.revision().0
}

fn discard(session: &mut EditorSession, native_id: u32, created: u64) -> Value {
    let revision = session.revision().0;
    dispatch_result(
        session,
        "extra-action-point.discard-unused",
        json!({"expectedRevision": revision, "source": format!("extra-action-point:{native_id}"), "createdRevision": created}),
    )
    .expect("a kept point is an answer, not an error")
}

fn add_timeline(session: &mut EditorSession, owner: &str, steps: Value) {
    let revision = session.revision().0;
    dispatch_result(
        session,
        "enhanced-timeline.upsert",
        json!({"expectedRevision": revision, "timeline": {"ownerId": owner, "steps": steps}}),
    )
    .expect("store the timeline");
}

// Reverting a Timed draft removes the Extra Action Point it created only while
// that point is still the blank one the stated edit made and nothing uses it.
#[test]
fn discarding_removes_only_the_blank_point_the_stated_edit_created() {
    let mut session = enhanced_session();
    let created = create_point(&mut session, 60);
    assert_eq!(discard(&mut session, 60, created - 1)["reason"], "edited");
    let removed = discard(&mut session, 60, created);
    assert_eq!(removed["deleted"], true);
    let row = session
        .snapshot()
        .extra_action_points
        .iter()
        .find(|row| row.native_id == NativeRecordId(60))
        .cloned()
        .unwrap();
    assert_eq!(
        row.chance_percent, 0,
        "the slot returns to a blank, reusable row"
    );

    // An undo and redo since the create shift history, so the point stays.
    let created = create_point(&mut session, 61);
    for method in ["history.undo", "history.redo"] {
        let revision = session.revision().0;
        dispatch_result(&mut session, method, json!({"expectedRevision": revision}))
            .expect("move through history");
    }
    assert_eq!(discard(&mut session, 61, created)["reason"], "edited");
}

#[test]
fn discarding_keeps_a_point_with_a_timeline_or_a_use() {
    let mut session = enhanced_session();
    let created = create_point(&mut session, 62);
    add_timeline(&mut session, "extra-action-point:62", json!([]));
    let kept = discard(&mut session, 62, created);
    assert_eq!(kept["deleted"], false);
    assert_eq!(
        kept["reason"], "has-timeline",
        "an empty Enhanced timeline is still authored"
    );

    let created = create_point(&mut session, 63);
    add_timeline(
        &mut session,
        "extra-action-point:0",
        json!([{"kind": "classic", "action": {"slot": 0, "rawOpcode": 39, "targetNativeId": 63}}]),
    );
    assert_eq!(
        discard(&mut session, 63, created)["reason"],
        "in-use",
        "a Classic step inside an Enhanced timeline is a use"
    );

    let created = create_point(&mut session, 64);
    assert_eq!(discard(&mut session, 64, created)["reason"], "in-use");
}

#[test]
fn discarding_without_a_created_revision_is_refused() {
    let mut session = enhanced_session();
    create_point(&mut session, 65);
    assert!(
        dispatch_result(
            &mut session,
            "extra-action-point.discard-unused",
            json!({"expectedRevision": 1, "source": "extra-action-point:65"}),
        )
        .is_err()
    );
}

// A Timed Encounter's Extra Action Point picker counts the steps the point
// runs: its Enhanced timeline when it has one, else its Classic actions.
#[test]
fn target_detail_counts_enhanced_steps_of_a_point() {
    let mut session = enhanced_session();
    create_point(&mut session, 66);
    let detail = |session: &mut EditorSession| {
        let targets = dispatch_result(
            session,
            "action-target.list",
            json!({"query": {"kind": "extra-action-point", "search": "=66", "limit": 8, "context": {}}}),
        )
        .expect("list Extra Action Point targets");
        targets["items"][0]["detail"].clone()
    };
    assert_eq!(detail(&mut session), "0 populated steps");
    add_timeline(
        &mut session,
        "extra-action-point:66",
        json!([{"kind": "classic", "action": {"slot": 0, "rawOpcode": 1, "targetNativeId": 1}}]),
    );
    assert_eq!(detail(&mut session), "1 populated step");
}

fn list(session: &mut EditorSession, mut params: Value) -> Value {
    params["offset"] = json!(0);
    params["limit"] = json!(128);
    dispatch_result(session, "extra-action-point.list", params).expect("list Extra Action Points")
}
