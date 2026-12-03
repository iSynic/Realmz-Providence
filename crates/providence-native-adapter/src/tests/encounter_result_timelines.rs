use crate::demo::demo_snapshot;
use crate::dispatch_result;
use providence_core::model::{
    AuthoringTarget, ClassicAction, ComplexEncounter, EnhancedProgramTimeline,
    EnhancedTimelineStep, NativeRecordId, StableId,
};
use providence_core::session::EditorSession;
use serde_json::{Value, json};

// The result tabs read every count in one request; a result without a
// timeline is null, so the editor shows its Classic steps instead.
#[test]
fn result_timeline_counts_name_each_result_once() {
    let mut snapshot = demo_snapshot();
    snapshot.enhanced_timelines.push(EnhancedProgramTimeline {
        owner_id: StableId("complex-encounter:7:result:2".into()),
        steps: Vec::new(),
    });
    let mut session = EditorSession::new(snapshot);
    let counts = dispatch_result(
        &mut session,
        "enhanced-timeline.counts",
        json!({"encounter": "complex-encounter:7"}),
    )
    .expect("read the result counts");
    assert_eq!(counts["encounter"], "complex-encounter:7");
    assert_eq!(counts["counts"], json!([null, null, 0, null]));
}

fn complex(native_id: u32, rogue: Option<i8>) -> ComplexEncounter {
    ComplexEncounter {
        identity: StableId(format!("complex-encounter:{native_id}")),
        native_id: NativeRecordId(native_id),
        actions: Vec::new(),
        action_result: 0,
        word_result: 0,
        groups: [0; 8],
        spell_ids: [0; 10],
        spell_results: [0; 10],
        item_ids: [0; 5],
        item_results: [0; 5],
        can_back_out: true,
        thief: rogue.is_some(),
        max_times: 0,
        caste_success: 0,
        thief_success: rogue.unwrap_or(0),
        thief_fail: 0,
        prompt_message_native_id: 0,
        texts: std::array::from_fn(|index| {
            if index == 0 {
                format!("Lock {native_id}")
            } else {
                String::new()
            }
        }),
        authored: true,
    }
}

fn steps(count: usize) -> Vec<EnhancedTimelineStep> {
    (0..count)
        .map(|_| EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot: 0,
                raw_opcode: 0,
                target_native_id: 0,
            },
        })
        .collect()
}

// Rogue rows name their first three callers and count the rest, so the list
// needs no request per row.
#[test]
fn rogue_rows_name_three_callers_and_count_them_all() {
    let mut snapshot = demo_snapshot();
    snapshot.complex_encounters = (0..6)
        .map(|id| complex(id, (id != 2).then_some(0)))
        .collect();
    let mut session = EditorSession::new(snapshot);
    dispatch_result(
        &mut session,
        "encounter.create-rogue",
        json!({"kind": "rogue", "expectedRevision": 0}),
    )
    .expect("create Rogue Encounter 0");
    let listed = dispatch_result(
        &mut session,
        "encounter.list-rogue",
        json!({"offset": 0, "limit": 8}),
    )
    .expect("list Rogue rows");
    let row = &listed["items"][0];
    assert_eq!(row["nativeId"], 0);
    assert_eq!(row["callers"], json!([0, 1, 3]));
    assert_eq!(row["callerTotal"], 5);
}

fn draft(session: &mut EditorSession, identity: &str) -> Value {
    let opened = dispatch_result(
        session,
        "encounter.open-complex",
        json!({"identity": identity}),
    )
    .expect("open the Complex Encounter");
    let encounter = &opened["encounter"];
    let mut draft = json!({"source": identity, "steps": encounter["actions"]});
    for key in [
        "nativeId",
        "promptMessageNativeId",
        "canBackOut",
        "maxTimes",
        "actionResult",
        "wordResult",
        "groups",
        "spellIds",
        "spellResults",
        "itemIds",
        "itemResults",
        "thief",
        "casteSuccess",
        "thiefSuccess",
        "thiefFail",
        "texts",
    ] {
        draft[key] = encounter[key].clone();
    }
    draft
}

fn copy_session() -> EditorSession {
    let mut snapshot = demo_snapshot();
    snapshot.authoring_target = AuthoringTarget::RebuiltEnhanced;
    snapshot.complex_encounters = vec![complex(0, None), complex(1, None)];
    snapshot.enhanced_timelines = vec![
        EnhancedProgramTimeline {
            owner_id: StableId("complex-encounter:0:result:0".into()),
            steps: steps(2),
        },
        EnhancedProgramTimeline {
            owner_id: StableId("complex-encounter:1:result:3".into()),
            steps: steps(1),
        },
    ];
    EditorSession::new(snapshot)
}

fn owners(session: &EditorSession) -> Vec<(String, usize)> {
    session
        .snapshot()
        .enhanced_timelines
        .iter()
        .map(|item| (item.owner_id.0.clone(), item.steps.len()))
        .collect()
}

// Copy From rides on the record's Apply: the edited result's base is the
// source's steps, and a stale base refuses the whole request.
#[test]
fn copy_from_applies_with_the_record_or_not_at_all() {
    let mut session = copy_session();
    let before = session.snapshot().clone();
    let mut record = draft(&mut session, "complex-encounter:1");
    record["texts"][0] = json!("Pick the lock");
    let edited = json!({"ownerId": "complex-encounter:1:result:0", "steps": [
        {"kind": "classic", "action": {"slot": 0, "rawOpcode": 0, "targetNativeId": 0}},
        {"kind": "classic", "action": {"slot": 0, "rawOpcode": 0, "targetNativeId": 0}},
        {"kind": "classic", "action": {"slot": 0, "rawOpcode": 0, "targetNativeId": 0}}]});
    let stale = dispatch_result(
        &mut session,
        "encounter.apply-complex-draft",
        json!({"expectedRevision": 0, "draft": record, "copyResultsFrom": "complex-encounter:0",
            "enhancedTimeline": edited, "baseTimeline": {"steps": []}}),
    );
    assert!(
        stale.is_err(),
        "the source's result changed since Copy From read it"
    );
    assert_eq!(session.snapshot(), &before);

    let base = serde_json::to_value(&before.enhanced_timelines[0].steps).unwrap();
    dispatch_result(
        &mut session,
        "encounter.apply-complex-draft",
        json!({"expectedRevision": 0, "draft": record, "copyResultsFrom": "complex-encounter:0",
            "enhancedTimeline": edited, "baseTimeline": {"steps": base}}),
    )
    .expect("record, copied results and edited result apply together");
    assert_eq!(
        owners(&session),
        vec![
            ("complex-encounter:0:result:0".into(), 2),
            ("complex-encounter:1:result:0".into(), 3),
        ]
    );
    assert_eq!(
        session.snapshot().complex_encounters[1].texts[0],
        "Pick the lock"
    );
    assert_eq!(session.undo_history().len(), 1, "one undo entry");
}

#[test]
fn record_apply_refuses_a_timeline_another_encounter_owns() {
    let mut session = copy_session();
    let before = session.snapshot().clone();
    let record = draft(&mut session, "complex-encounter:1");
    let refused = dispatch_result(
        &mut session,
        "encounter.apply-complex-draft",
        json!({"expectedRevision": 0, "draft": record,
            "enhancedTimeline": {"ownerId": "complex-encounter:0:result:0", "steps": []}}),
    );
    assert!(refused.is_err());
    assert_eq!(session.snapshot(), &before);
}

// A stale base reaches the host as data: id-free text plus the code and the
// owner of the changed steps, so it can name the result and offer Reopen.
#[test]
fn a_stale_base_names_its_owner_as_data_not_in_the_text() {
    let mut session = copy_session();
    let record = draft(&mut session, "complex-encounter:1");
    let request = json!({"id": 7, "method": "encounter.apply-complex-draft", "params": {
        "expectedRevision": 0, "draft": record, "baseTimeline": {"steps": []},
        "enhancedTimeline": {"ownerId": "complex-encounter:1:result:0", "steps": []}}});
    let mut output = Vec::new();
    crate::transport::serve_io(
        &mut session,
        None,
        std::io::Cursor::new(request.to_string() + "\n"),
        &mut output,
    )
    .unwrap();
    let response: Value = serde_json::from_slice(&output).unwrap();
    assert_eq!(response["ok"], false);
    assert_eq!(
        response["errorDetail"],
        json!({"code": "timeline-base-changed", "ownerId": "complex-encounter:1:result:0"})
    );
    let text = response["error"].as_str().unwrap();
    assert!(
        text.contains("changed elsewhere") && !text.contains("complex-encounter"),
        "{text}"
    );
    assert_eq!(session.revision().0, 0);
}

#[test]
fn copy_from_refuses_steps_that_are_not_an_encounter_result() {
    let mut session = copy_session();
    let before = session.snapshot().clone();
    let record = draft(&mut session, "complex-encounter:1");
    let refused = dispatch_result(
        &mut session,
        "encounter.apply-complex-draft",
        json!({"expectedRevision": 0, "draft": record, "copyResultsFrom": "complex-encounter:0",
            "enhancedTimeline": {"ownerId": "complex-encounter:1", "steps": []}, "baseTimeline": null}),
    );
    assert!(refused.unwrap_err().contains("not an encounter result"));
    assert_eq!(session.snapshot(), &before);
}
