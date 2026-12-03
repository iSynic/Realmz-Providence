//! A shared client's staged record edit names the revision it read the record at.
use super::*;

fn commit(fixture: &mut Fixture, client: u64, tool: &str, arguments: Value) -> Response {
    let mut params = fixture.meta();
    params["steps"] = json!([{"name":"edit","tool":tool,"arguments":arguments}]);
    let prepared = fixture.request(client, "changes.prepare", params);
    if !prepared.ok {
        return prepared;
    }
    let mut commit = fixture.meta();
    commit["previewToken"] = prepared.result.unwrap()["previewToken"].clone();
    commit["operationId"] = json!(format!("{tool}-{}", fixture.session.revision().0));
    fixture.request(client, "changes.commit", commit)
}

fn update(id: u32, text: &str, base: u64) -> Value {
    json!({"identity":format!("message:{id}"),"text":text,"baseRevision":base})
}

#[test]
fn a_staged_edit_from_before_another_clients_change_is_refused() {
    let mut fixture = Fixture::new();
    fixture.attach(1, "mcp");
    fixture.attach(2, "mcp");
    for id in [1, 2] {
        let created = commit(
            &mut fixture,
            1,
            "providence_message_create",
            json!({"nativeId":id,"text":"Café"}),
        );
        assert!(created.ok, "{:?}", created.error);
    }
    let read_at = fixture.session.revision().0;
    let edited = commit(
        &mut fixture,
        1,
        "providence_message_update",
        update(1, "first client", read_at),
    );
    assert!(edited.ok, "{:?}", edited.error);

    let stale = commit(
        &mut fixture,
        2,
        "providence_message_update",
        update(1, "second client", read_at),
    );
    let error = stale.error.unwrap();
    assert!(
        error.starts_with("record-base-changed:message:1\n"),
        "{error}"
    );
    assert!(error.ends_with("no changes committed."), "{error}");
    assert_eq!(fixture.session.snapshot().messages[0].text, "first client");

    let untouched = commit(
        &mut fixture,
        2,
        "providence_message_update",
        update(2, "second client", read_at),
    );
    assert!(untouched.ok, "{:?}", untouched.error);
    assert_eq!(fixture.session.snapshot().messages[1].text, "second client");
}

fn native_update(fixture: &Fixture, id: u32, text: &str, read_at: u64, base: bool) -> Value {
    let operation = format!("{id}-{text}").replace(' ', "-");
    let mut params = json!({"expectedRevision":read_at,"operationId":format!("{operation:0>64}"),"identity":format!("message:{id}"),"text":text});
    if base {
        params["baseRevision"] = json!(read_at);
    }
    params["_hostSession"] = fixture.meta();
    params
}

#[test]
fn a_native_draft_applies_after_another_client_changes_a_different_record() {
    let mut fixture = Fixture::new();
    fixture.attach(1, "native");
    fixture.attach(2, "native");
    for id in [1, 2] {
        let mut created = json!({"expectedRevision":fixture.session.revision(),"operationId":format!("{id:0>64}"),"nativeId":id,"text":"Café"});
        created["_hostSession"] = fixture.meta();
        let created = fixture.request(2, "message.create", created);
        assert!(created.ok, "{:?}", created.error);
    }
    let read_at = fixture.session.revision().0;
    let elsewhere = native_update(&fixture, 2, "second client", read_at, false);
    let elsewhere = fixture.request(2, "message.update", elsewhere);
    assert!(elsewhere.ok, "{:?}", elsewhere.error);

    let unbased = native_update(&fixture, 1, "no base", read_at, false);
    fixture.reject(1, "message.update", unbased, "revision-conflict");
    let stale = native_update(&fixture, 2, "stale draft", read_at, true);
    let refused = fixture.request(1, "message.update", stale);
    assert_eq!(
        refused.error_detail,
        Some(json!({"code":"record-base-changed","recordId":"message:2"}))
    );

    let draft = native_update(&fixture, 1, "draft", read_at, true);
    let applied = fixture.request(1, "message.update", draft);
    assert!(applied.ok, "{:?}", applied.error);
    let texts: Vec<_> = fixture
        .session
        .snapshot()
        .messages
        .iter()
        .map(|m| m.text.clone())
        .collect();
    assert_eq!(texts, ["draft", "second client"]);
}
