use super::*;
use crate::catalogs::CatalogViews;
use providence_core::model::{ProjectSnapshot, StableId};
use std::io::Cursor;

#[test]
fn command_labels_name_one_numbered_record_or_count_several() {
    let point = [StableId("action-point:land:0:2".into())];
    assert_eq!(
        command_label("action-point.apply-draft", &point),
        "Apply Action Point 2"
    );
    assert_eq!(
        command_label(
            "status-effect.upsert",
            &[StableId("status-effect:4".into())]
        ),
        "Update Status Effect 4"
    );
    let several = [StableId("message:1".into()), StableId("message:2".into())];
    assert_eq!(
        command_label("text.import-apply", &several),
        "Import Text (2 changes)"
    );
    assert_eq!(
        command_label("project.import-repair.apply", &[]),
        "Apply Project"
    );
}

#[test]
fn change_set_labels_are_bounded_and_marked_as_assistant_edits() {
    let step = json!({"tool":"providence_message_create"});
    assert_eq!(
        change_set_label(&json!({}), std::slice::from_ref(&step)).unwrap(),
        "MCP: Create Message"
    );
    assert_eq!(
        change_set_label(
            &json!({"label":" build \n scripts "}),
            &[step.clone(), step.clone()]
        )
        .unwrap(),
        "MCP: build scripts (2 changes)"
    );
    for label in [json!(""), json!("x".repeat(121)), json!(7)] {
        assert!(change_set_label(&json!({ "label": label }), std::slice::from_ref(&step)).is_err());
    }
}

#[test]
fn a_confirmation_refusal_round_trips_as_structured_detail() {
    let mut session = EditorSession::new(ProjectSnapshot::new_authored(StableId("p".into())));
    session
        .execute_attributed(
            providence_core::session::ExpectedRevisionCommand {
                expected_revision: Revision(0),
                command: providence_core::session::EditorCommand::CreateMap {
                    level_type: providence_core::model::LevelType::Land,
                },
            },
            HistoryAttribution {
                operation_id: "a".into(),
                client_kind: "mcp".into(),
                label: "MCP: Create Map".into(),
                client_id: "mcp:a".into(),
                session_id: "host".into(),
            },
        )
        .unwrap();
    let error = navigate(
        &mut session,
        &json!({"expectedRevision":1,(REQUESTER_PARAM):{"clientId":"native:b","sessionId":"host"}}),
        HistoryDirection::Undo,
    )
    .unwrap_err();
    let (text, detail) = refusal_detail(error);
    assert!(text.starts_with("history-confirmation-required: Undo 'MCP: Create Map'"));
    let detail = detail.unwrap();
    assert_eq!(detail["step"]["label"], "MCP: Create Map");
    assert_eq!(detail["step"]["clientKind"], "mcp");
    assert_eq!(session.revision(), Revision(1));
    let invalid = navigate(
        &mut session,
        &json!({"expectedRevision":1,"confirmOtherClient":"yes"}),
        HistoryDirection::Undo,
    );
    assert_eq!(invalid.unwrap_err(), "confirmOtherClient must be a boolean");
}

fn serve(session: &mut EditorSession, requests: &[Value]) -> Vec<Value> {
    let input = requests
        .iter()
        .map(|request| format!("{request}\n"))
        .collect::<String>();
    let mut output = Vec::new();
    crate::transport::serve_io_with_libraries(
        session,
        None,
        CatalogViews::default(),
        None,
        None,
        Cursor::new(input),
        &mut output,
    )
    .unwrap();
    serde_json::Deserializer::from_slice(&output)
        .into_iter::<Value>()
        .map(Result::unwrap)
        .collect()
}

#[test]
fn a_standalone_connection_owns_its_edits_but_not_an_earlier_connections() {
    let mut session = EditorSession::new(ProjectSnapshot::new_authored(StableId("p".into())));
    let first = serve(
        &mut session,
        &[
            json!({"id":1,"method":"map.create","params":{"expectedRevision":0,"levelType":"land"}}),
            json!({"id":2,"method":"history.undo","params":{"expectedRevision":1}}),
        ],
    );
    assert_eq!(first[0]["result"]["undoStep"]["own"], true, "{}", first[0]);
    let label = first[0]["result"]["undoStep"]["label"].clone();
    assert!(
        label.as_str().unwrap().starts_with("Create Land "),
        "{label}"
    );
    assert_eq!(first[1]["result"]["historyStep"]["label"], label);
    assert_eq!(first[1]["result"]["redoStep"]["own"], true);

    let reopened = serve(
        &mut session,
        &[
            json!({"id":3,"method":"session.describe","params":{}}),
            json!({"id":4,"method":"history.redo","params":{"expectedRevision":2}}),
            json!({"id":5,"method":"history.redo","params":{"expectedRevision":2,"confirmOtherClient":true}}),
        ],
    );
    assert_eq!(
        reopened[0]["result"]["redoStep"]["origin"],
        "earlier-session"
    );
    assert_eq!(reopened[1]["ok"], false);
    assert_eq!(
        reopened[1]["errorDetail"]["code"],
        "history-confirmation-required"
    );
    assert_eq!(reopened[2]["ok"], true, "{}", reopened[2]);
    assert_eq!(reopened[2]["result"]["revision"], 3);
}
