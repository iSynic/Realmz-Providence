//! Shared Undo names its next step and never silently reverts another
//! client's or an earlier session's entry.
use super::*;

const MCP: u64 = 1;
const NATIVE: u64 = 2;

fn commit_labelled_messages(fixture: &mut Fixture) {
    let mut params = fixture.meta();
    params["label"] = json!("build   Wyrm Barrow scripts");
    params["steps"] = json!([
        {"name":"one","tool":"providence_message_create","arguments":{"nativeId":1,"text":"One"}},
        {"name":"two","tool":"providence_message_create","arguments":{"nativeId":2,"text":"Two"}}
    ]);
    let prepared = fixture.request(MCP, "changes.prepare", params);
    assert!(prepared.ok, "{:?}", prepared.error);
    let mut commit = fixture.meta();
    commit["previewToken"] = prepared.result.unwrap()["previewToken"].clone();
    commit["operationId"] = json!("assistant-scripts");
    let committed = fixture.request(MCP, "changes.commit", commit);
    assert!(committed.ok, "{:?}", committed.error);
    let step = &committed.result.unwrap()["undoStep"];
    assert_eq!(step["label"], "MCP: build Wyrm Barrow scripts (2 changes)");
    assert_eq!(step["own"], true);
}

fn history(
    fixture: &mut Fixture,
    client: u64,
    method: &str,
    operation: &str,
    confirm: bool,
) -> Response {
    let mut params = fixture.meta();
    params["operationId"] = json!(operation);
    if confirm {
        params["confirmOtherClient"] = json!(true);
    }
    fixture.request(client, method, params)
}

fn ready_native(fixture: &mut Fixture) {
    fixture.attach(NATIVE, "native");
    let mut params = fixture.meta();
    params["active"] = json!(false);
    assert!(fixture.request(NATIVE, "session.draft", params).ok);
}

#[test]
fn another_clients_change_set_needs_confirmation_and_stays_unchanged_until_then() {
    let mut fixture = Fixture::new();
    fixture.attach(MCP, "mcp");
    commit_labelled_messages(&mut fixture);
    ready_native(&mut fixture);
    let described = fixture
        .request(NATIVE, "session.describe", fixture.meta())
        .result
        .unwrap();
    assert_eq!(described["undoStep"]["origin"], "other-client");
    assert_eq!(described["undoStep"]["own"], false);
    assert_eq!(described["undoStep"]["clientKind"], "mcp");
    assert!(described["redoStep"].is_null());

    let before = fixture.session.persisted_state();
    let refused = history(&mut fixture, NATIVE, "history.undo", "silent-undo", false);
    assert!(!refused.ok && refused.outcome_unknown.is_none());
    assert_eq!(
        refused.error.as_deref(),
        Some(
            "history-confirmation-required: Undo 'MCP: build Wyrm Barrow scripts (2 changes)' made by another client? Confirm with confirmOtherClient to revert it."
        )
    );
    let detail = refused.error_detail.unwrap();
    assert_eq!(detail["code"], "history-confirmation-required");
    assert_eq!(detail["step"]["direction"], "undo");
    assert_eq!(detail["step"]["origin"], "other-client");
    assert_eq!(fixture.session.persisted_state(), before);
    let (_, stored) = ProjectStore::open_session(fixture.root.path()).unwrap();
    assert_eq!(
        stored.persisted_state(),
        before,
        "a refusal must not checkpoint"
    );

    let undone = history(&mut fixture, NATIVE, "history.undo", "confirmed-undo", true);
    assert!(undone.ok, "{:?}", undone.error);
    let result = undone.result.unwrap();
    assert_eq!(result["revision"], 2);
    assert_eq!(
        result["historyStep"]["label"],
        "MCP: build Wyrm Barrow scripts (2 changes)"
    );
    assert_eq!(result["redoStep"]["origin"], "other-client");
    let redo = history(&mut fixture, NATIVE, "history.redo", "silent-redo", false);
    assert_eq!(redo.error_detail.unwrap()["step"]["direction"], "redo");
    assert_eq!(fixture.session.revision().0, 2);
}

#[test]
fn own_native_edits_are_named_and_move_without_confirmation() {
    let mut fixture = Fixture::new();
    ready_native(&mut fixture);
    let mut create = fixture.meta();
    create["levelType"] = json!("land");
    create["operationId"] = json!(providence_session_client::new_operation_id());
    let created = fixture.request(NATIVE, "map.create", create);
    assert!(created.ok, "{:?}", created.error);
    let described = fixture
        .request(NATIVE, "session.describe", fixture.meta())
        .result
        .unwrap();
    let label = described["undoStep"]["label"].as_str().unwrap().to_owned();
    assert!(label.starts_with("Create Land "), "{label}");
    assert_eq!(described["undoStep"]["own"], true);

    let undone = history(&mut fixture, NATIVE, "history.undo", "own-undo", false);
    assert!(undone.ok, "{:?}", undone.error);
    let result = undone.result.unwrap();
    assert_eq!(result["historyStep"]["label"], label.as_str());
    assert_eq!(result["redoStep"]["own"], true);
    assert!(history(&mut fixture, NATIVE, "history.redo", "own-redo", false).ok);
}

#[test]
fn an_assistant_must_confirm_its_earlier_sessions_change_after_reopen() {
    let mut fixture = Fixture::new();
    fixture.attach(MCP, "mcp");
    commit_labelled_messages(&mut fixture);
    assert!(history(&mut fixture, MCP, "history.undo", "own-mcp-undo", false).ok);
    assert!(history(&mut fixture, MCP, "history.redo", "own-mcp-redo", false).ok);

    // A restarted host has a new generation, and the reconnecting assistant a new identity.
    fixture.state = state::State::new("restarted-token", &[]);
    let restarted = fixture.request(3, "host.attach", json!({"token":"restarted-token","protocol":providence_session_client::HOST_PROTOCOL,"client":{"kind":"mcp","owner":"","fileAccess":null,"supportInputs":[],"authority":providence_session_client::authority_identity(),"build":providence_core::build_identity::current("providence-native-adapter")}}));
    assert!(restarted.ok, "{:?}", restarted.error);
    let revision = fixture.session.revision();
    let refused = history(&mut fixture, 3, "history.undo", "reopened-undo", false);
    assert_eq!(
        refused.error_detail.unwrap()["step"]["origin"],
        "earlier-session"
    );
    assert_eq!(fixture.session.revision(), revision);
    let confirmed = history(
        &mut fixture,
        3,
        "history.undo",
        "reopened-undo-confirmed",
        true,
    );
    assert!(confirmed.ok, "{:?}", confirmed.error);
}

fn attach_native_connection(fixture: &mut Fixture, client: u64, owner: &str, history: &str) {
    let attached = fixture.request(client, "host.attach", json!({"token":"fixture-token","protocol":providence_session_client::HOST_PROTOCOL,"client":{"kind":"native","owner":owner,"historyOwner":history,"fileAccess":null,"supportInputs":[],"authority":providence_session_client::authority_identity(),"build":providence_core::build_identity::current("providence-native-adapter")}}));
    assert!(attached.ok, "{:?}", attached.error);
    let mut params = fixture.meta();
    params["active"] = json!(false);
    assert!(fixture.request(client, "session.draft", params).ok);
}

#[test]
fn a_native_editor_keeps_its_history_across_the_connection_a_reopen_replaces() {
    let mut fixture = Fixture::new();
    attach_native_connection(&mut fixture, NATIVE, "connection-1", "editor-process");
    let mut create = fixture.meta();
    create["levelType"] = json!("land");
    create["operationId"] = json!(providence_session_client::new_operation_id());
    assert!(fixture.request(NATIVE, "map.create", create).ok);

    // Reopen attaches a new connection before the old one leaves.
    attach_native_connection(&mut fixture, 3, "connection-2", "editor-process");
    let undone = history(&mut fixture, 3, "history.undo", "reopened-own-undo", false);
    assert!(undone.ok, "{:?}", undone.error);
    assert!(history(&mut fixture, 3, "history.redo", "reopened-own-redo", false).ok);

    attach_native_connection(&mut fixture, 4, "connection-3", "another-editor");
    let revision = fixture.session.revision();
    let refused = history(&mut fixture, 4, "history.undo", "other-editor-undo", false);
    assert_eq!(
        refused.error_detail.unwrap()["step"]["origin"],
        "other-client"
    );
    assert_eq!(fixture.session.revision(), revision);
}
