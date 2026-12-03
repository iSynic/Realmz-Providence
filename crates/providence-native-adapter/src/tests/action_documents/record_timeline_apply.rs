use super::*;

fn draft(descriptor: &str) -> Value {
    json!({
        "source": "extra-action-point:40",
        "descriptor": descriptor,
        "header": {"classicDoorId": 22, "postActionLevel": 3,
            "postActionX": 4, "postActionY": 5, "chancePercent": 82},
        "steps": [{"slot": 0, "actionIdentity": "realmz.action.1", "targetNativeId": 47}]
    })
}

fn timeline(owner: &str, steps: usize) -> Value {
    let step =
        json!({"kind": "classic", "action": {"slot": 0, "rawOpcode": 1, "targetNativeId": 47}});
    json!({"ownerId": owner, "steps": vec![step; steps]})
}

fn descriptor(session: &EditorSession) -> String {
    session
        .snapshot()
        .script_descriptors
        .iter()
        .find(|item| item.source.0 == "extra-action-point:40")
        .map_or_else(String::new, |item| item.text.clone())
}

// A footer Apply sends the record draft with its timeline: both land in one
// revision, and a refusal of either half changes nothing.
#[test]
fn a_record_and_its_timeline_apply_together_or_not_at_all() {
    let mut session = EditorSession::new(demo_snapshot());
    let refused = dispatch_result(
        &mut session,
        "extra-action-point.apply-draft",
        json!({"expectedRevision": 0, "draft": draft("Moon Gate"),
            "enhancedTimeline": timeline("extra-action-point:40", 2)}),
    );
    assert!(
        refused.is_err(),
        "Classic projects refuse Enhanced timelines"
    );
    assert_eq!(session.revision().0, 0);
    assert_ne!(
        descriptor(&session),
        "Moon Gate",
        "the record half was kept"
    );

    dispatch_result(
        &mut session,
        "authoring-target.set",
        json!({"expectedRevision": 0, "target": "rebuilt-enhanced"}),
    )
    .expect("switch to Rebuilt Enhanced");
    let applied = dispatch_result(
        &mut session,
        "extra-action-point.apply-draft",
        json!({"expectedRevision": 1, "draft": draft("Moon Gate"),
            "enhancedTimeline": timeline("extra-action-point:40", 2), "baseTimeline": null}),
    )
    .expect("apply the record and its steps");
    assert_eq!(applied["change"]["revision"], 2);
    assert_eq!(descriptor(&session), "Moon Gate");
    assert_eq!(session.snapshot().enhanced_timelines[0].steps.len(), 2);

    let stale = dispatch_result(
        &mut session,
        "extra-action-point.apply-draft",
        json!({"expectedRevision": 2, "draft": draft("Moon Gate II"),
            "enhancedTimeline": timeline("extra-action-point:40", 3), "baseTimeline": null}),
    );
    assert!(
        stale.unwrap_err().contains("changed elsewhere"),
        "steps changed since opening are not overwritten"
    );
    assert_eq!(descriptor(&session), "Moon Gate");

    let foreign = dispatch_result(
        &mut session,
        "extra-action-point.apply-draft",
        json!({"expectedRevision": 2, "draft": draft("Moon Gate II"),
            "enhancedTimeline": timeline("extra-action-point:41", 1)}),
    );
    assert!(
        foreign.is_err(),
        "a record cannot write another record's steps"
    );
    assert_eq!(session.revision().0, 2);

    dispatch_result(
        &mut session,
        "enhanced-timeline.upsert",
        json!({"expectedRevision": 2, "timeline": timeline("extra-action-point:40", 1),
            "baseTimeline": timeline("extra-action-point:40", 2)}),
    )
    .expect("a matching base applies");
}

#[test]
fn action_point_catalog_reports_steps_and_whole_map_occupancy() {
    let mut session = EditorSession::new(demo_snapshot());
    let map = session
        .snapshot()
        .world
        .action_points
        .iter()
        .find(|row| row.coordinate.is_some())
        .map(|row| (row.level_type, row.level_index, row.identity.clone()))
        .expect("demo has a placed Action Point");
    let map_identity = session
        .snapshot()
        .world
        .maps
        .iter()
        .find(|level| level.level_type == map.0 && level.native_index == map.1)
        .unwrap()
        .identity
        .0
        .clone();
    let placed = session
        .snapshot()
        .world
        .action_points
        .iter()
        .filter(|row| row.level_type == map.0 && row.level_index == map.1)
        .filter(|row| row.coordinate.is_some())
        .count();
    let listed = dispatch_result(
        &mut session,
        "action-point.list",
        json!({"mapIdentity": map_identity, "offset": 0, "limit": 1, "search": "no such point"}),
    )
    .expect("list Action Points");
    assert_eq!(listed["total"], 0);
    assert_eq!(listed["occupied"].as_array().unwrap().len(), placed);
    assert!(listed["items"].as_array().unwrap().is_empty());
    let every = dispatch_result(
        &mut session,
        "action-point.list",
        json!({"mapIdentity": map_identity, "offset": 0, "limit": 100}),
    )
    .unwrap();
    let row = every["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["identity"] == map.2.0)
        .unwrap();
    assert_eq!(row["enhancedSteps"], Value::Null);
}

// Timeline steps report a target that is only an empty slot like a missing one.
#[test]
fn target_lists_mark_empty_messages_and_extra_action_points() {
    let mut snapshot = demo_snapshot();
    let message = snapshot.messages[0].native_id.0;
    snapshot.messages[0].text = "  ".into();
    let slot = snapshot.extra_action_points[0].native_id.0;
    // A row with settings and no steps is still a real record.
    let mut settings_only = snapshot.extra_action_points[0].clone();
    let filled = snapshot
        .extra_action_points
        .iter()
        .map(|row| row.native_id.0)
        .max()
        .unwrap()
        + 1;
    settings_only.identity = StableId(format!("extra-action-point:{filled}"));
    settings_only.native_id = NativeRecordId(filled);
    settings_only.chance_percent = 50;
    snapshot.extra_action_points.push(settings_only);
    let row = &mut snapshot.extra_action_points[0];
    row.classic_door_id = 0;
    row.post_action_level = 0;
    row.post_action_x = 0;
    row.post_action_y = 0;
    row.chance_percent = 0;
    row.actions.clear();
    let mut session = EditorSession::new(snapshot);
    let blank = |session: &mut EditorSession, kind: &str, value: u32| {
        let page = dispatch_result(
            session,
            "action-target.list",
            json!({"query": {"kind": kind, "search": "", "limit": 128}}),
        )
        .expect("list targets");
        page["items"]
            .as_array()
            .unwrap()
            .iter()
            .find(|item| item["value"] == value)
            .map(|item| item["blank"].clone())
    };
    assert_eq!(blank(&mut session, "message", message), Some(json!(true)));
    assert_eq!(
        blank(&mut session, "extra-action-point", slot),
        Some(json!(true))
    );
    assert_eq!(
        blank(&mut session, "extra-action-point", filled),
        Some(json!(false))
    );
}

// A Global hook reads Extra Action Point 0 as "none", so + New for a hook skips it.
#[test]
fn a_record_made_for_a_global_hook_is_never_extra_action_point_zero() {
    let mut snapshot = demo_snapshot();
    snapshot.extra_action_points.clear();
    let mut session = EditorSession::new(snapshot);
    let revision = session.revision();
    let created = dispatch_result(
        &mut session,
        "extra-action-point.create",
        json!({"expectedRevision": revision, "forHook": true}),
    )
    .expect("create for a hook");
    // Earlier IDs are padded as blank rows; the record made is the last one.
    let changed = created["changedEntities"].as_array().unwrap();
    assert_eq!(
        changed.last(),
        Some(&json!("extra-action-point:1")),
        "{created}"
    );
}
