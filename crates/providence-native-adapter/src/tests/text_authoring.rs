use crate::history_steps::confirmed;
use crate::{demo::demo_snapshot, dispatch_result};
use providence_core::session::{EditorCommand, EditorSession, ExpectedRevisionCommand, Revision};
use providence_core::text_authoring::{DIVINITY_TEXT_SEPARATOR, MessageTextChange};
use providence_storage::ProjectStore;
use serde_json::{Value, json};
use std::io::Cursor;

#[test]
fn reviewed_file_import_is_atomic_durable_and_one_undo_after_save_reopen() {
    let temporary = tempfile::tempdir().unwrap();
    let snapshot = demo_snapshot();
    let store = ProjectStore::create(temporary.path().join("project"), &snapshot).unwrap();
    let mut session = EditorSession::new(snapshot.clone());
    let path = temporary.path().join("Export Text.txt");
    dispatch_result(&mut session, "text.export-file", json!({"path":path})).unwrap();
    assert_eq!(session.revision(), Revision(0));
    let content = ["Café “Gate”", "Captain's new message", "Last"].join(DIVINITY_TEXT_SEPARATOR);
    std::fs::write(&path, &content).unwrap();
    let review = dispatch_result(
        &mut session,
        "text.import-review",
        json!({"expectedRevision":0,"path":path,"limit":1}),
    )
    .unwrap();
    assert_eq!(review["total"], 3);
    assert_eq!(review["items"].as_array().unwrap().len(), 1);
    assert_eq!(review["canApply"], true);
    let params = json!({"expectedRevision":0,"path":path,"reviewToken":review["reviewToken"]});
    let inspect = dispatch_result(&mut session,"text.import-inspect",json!({"expectedRevision":0,"path":path,"reviewToken":review["reviewToken"],"identity":"message:47"})).unwrap();
    assert_eq!(inspect["change"]["text"], "Captain's new message");
    assert_eq!(inspect["change"]["expectedText"], snapshot.messages[1].text);
    let mut output = Vec::new();
    crate::transport::serve_io(
        &mut session,
        Some(&store),
        Cursor::new(
            json!({"id":1,"method":"text.import-apply","params":params}).to_string() + "\n",
        ),
        &mut output,
    )
    .unwrap();
    let response: Value = serde_json::from_slice(&output).unwrap();
    assert_eq!(response["ok"], true);
    assert_eq!(response["result"]["revision"], 1);
    let saved =
        crate::dispatch_result_with_store(&mut session, Some(&store), "project.save", json!({}))
            .unwrap();
    assert_eq!(saved["canUndo"], true);
    let (_, mut reopened) = ProjectStore::open_session(temporary.path().join("project")).unwrap();
    assert_eq!(reopened.snapshot().messages[0].text, "Café “Gate”");
    dispatch_result(&mut reopened, "history.undo", confirmed(1)).unwrap();
    assert_eq!(reopened.snapshot(), &snapshot);
    dispatch_result(&mut reopened, "history.redo", confirmed(2)).unwrap();
    assert_eq!(reopened.snapshot(), session.snapshot());
}

#[test]
fn changed_file_revision_allocation_and_invalid_text_cannot_partially_apply() {
    let temporary = tempfile::tempdir().unwrap();
    let path = temporary.path().join("review.txt");
    let mut session = EditorSession::new(demo_snapshot());
    let before = session.snapshot().clone();
    let content = ["First", "Second", "Third"].join(DIVINITY_TEXT_SEPARATOR);
    std::fs::write(&path, &content).unwrap();
    let review = dispatch_result(
        &mut session,
        "text.import-review",
        json!({"expectedRevision":0,"path":path}),
    )
    .unwrap();
    std::fs::write(&path, content.replace("Third", "changed outside editor")).unwrap();
    let params = json!({"expectedRevision":0,"path":path,"reviewToken":review["reviewToken"]});
    assert!(
        dispatch_result(&mut session, "text.import-apply", params)
            .unwrap_err()
            .contains("changed since review")
    );
    std::fs::write(
        &path,
        ["First", "🐉", "Third"].join(DIVINITY_TEXT_SEPARATOR),
    )
    .unwrap();
    let invalid = dispatch_result(
        &mut session,
        "text.import-review",
        json!({"expectedRevision":0,"path":path}),
    )
    .unwrap();
    assert_eq!(invalid["invalid"], 1);
    assert_eq!(invalid["canApply"], false);
    assert!(
        dispatch_result(
            &mut session,
            "text.import-apply",
            json!({"expectedRevision":0,"path":path,"reviewToken":invalid["reviewToken"]})
        )
        .is_err()
    );
    assert_eq!(session.snapshot(), &before);
    assert_eq!(session.revision(), Revision(0));
}

#[test]
fn stale_or_duplicated_import_rows_cannot_partially_change_the_document() {
    let mut session = EditorSession::new(demo_snapshot());
    let before = session.snapshot().clone();
    let changes = before
        .messages
        .iter()
        .take(2)
        .map(|message| MessageTextChange {
            identity: message.identity.clone(),
            native_id: message.native_id,
            expected_text: message.text.clone(),
            text: "Valid".into(),
        })
        .collect::<Vec<_>>();
    let mut stale = changes.clone();
    stale[1].expected_text = "Other record".into();
    assert!(
        session
            .execute(ExpectedRevisionCommand {
                expected_revision: Revision(0),
                command: EditorCommand::AuthorStrings(
                    providence_core::text_authoring::StringEdit::Import { changes: stale }
                )
            })
            .is_err()
    );
    let mut duplicated = changes.clone();
    duplicated.push(changes[0].clone());
    assert!(
        session
            .execute(ExpectedRevisionCommand {
                expected_revision: Revision(0),
                command: EditorCommand::AuthorStrings(
                    providence_core::text_authoring::StringEdit::Import {
                        changes: duplicated
                    }
                )
            })
            .is_err()
    );
    assert_eq!(session.snapshot(), &before);
}

#[test]
fn strings_presence_does_not_create_labels_in_a_fresh_project() {
    let mut session = EditorSession::new(demo_snapshot());
    let result = dispatch_result(&mut session, "message.list", json!({})).unwrap();
    assert_eq!(result["optionLabelsPresent"], false);
    assert!(session.snapshot().option_labels.is_empty());
    let result = dispatch_result(
        &mut session,
        "text.inspect-draft",
        json!({"text":"Café 🐉","family":"option-label"}),
    )
    .unwrap();
    assert_eq!(result["feedback"]["replacementCharacters"], 1);
    assert_eq!(result["feedback"]["issues"][0]["column"], 6);
    assert_eq!(session.revision(), Revision(0));
}

#[test]
fn string_list_rows_count_the_whole_string_not_the_preview() {
    let mut session = EditorSession::new(demo_snapshot());
    let long = "x".repeat(300);
    for (native_id, text) in [(9001, long.as_str()), (9002, "Follow → the stones")] {
        let revision = session.revision().0;
        dispatch_result(
            &mut session,
            "message.create",
            json!({"expectedRevision": revision, "nativeId": native_id, "text": text}),
        )
        .unwrap();
    }
    let rows = dispatch_result(
        &mut session,
        "message.list",
        json!({"query": "", "limit": 128}),
    )
    .unwrap()["items"]
        .as_array()
        .unwrap()
        .clone();
    let row = |id: u64| {
        rows.iter()
            .find(|row| row["nativeId"] == id)
            .unwrap()
            .clone()
    };
    let long_row = row(9001);
    assert_eq!(long_row["text"].as_str().unwrap().chars().count(), 160);
    assert_eq!(long_row["characters"], 300);
    assert_eq!(long_row["encodedBytes"], 300);
    assert_eq!(long_row["tooLong"], true);
    assert_eq!(long_row["firstUnsupported"], Value::Null);
    let arrow_row = row(9002);
    assert_eq!(arrow_row["tooLong"], false);
    assert_eq!(arrow_row["unsupportedCharacters"], 1);
    assert_eq!(arrow_row["firstUnsupported"], "→");
    let near_limit = dispatch_result(
        &mut session,
        "message.list",
        json!({"query": "", "limit": 128, "minimumCharacters": 240}),
    )
    .unwrap();
    assert!(
        near_limit["items"]
            .as_array()
            .unwrap()
            .iter()
            .any(|row| row["nativeId"] == 9001)
    );
    assert!(
        near_limit["items"]
            .as_array()
            .unwrap()
            .iter()
            .all(|row| row["characters"].as_u64().unwrap() >= 240)
    );
    let summary =
        dispatch_result(&mut session, "text.export-check", json!({})).unwrap()["summary"].clone();
    assert_eq!(
        summary["messageIssues"].as_u64().unwrap(),
        session
            .snapshot()
            .messages
            .iter()
            .filter(|message| {
                !providence_core::text_authoring::message_draft_feedback(&message.text).valid
            })
            .count() as u64
    );
    assert!(summary["messageIssues"].as_u64().unwrap() >= 2);
    let searched = dispatch_result(
        &mut session,
        "text.export-check",
        json!({"query": "stones", "family": "option-label"}),
    )
    .unwrap();
    assert_eq!(searched["searchSummary"]["messageIssues"], 1);
    assert_eq!(searched["searchSummary"]["messages"], 1);
    assert_eq!(
        searched["summary"]["messageIssues"],
        summary["messageIssues"]
    );
}

/// The editor marks characters Classic can't show while the author types, using its own copy of
/// the Classic character table (godot/src/classic_text.gd). This keeps that copy equal to the
/// core encoder for every character in the Basic Multilingual Plane.
#[test]
fn editor_classic_character_table_matches_the_core_encoder() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../godot/src/classic_text.gd"
    );
    let source = std::fs::read_to_string(path).unwrap();
    let line = source
        .lines()
        .find(|line| line.starts_with("const HIGH := \""))
        .expect("classic_text.gd declares HIGH");
    let quoted = &line["const HIGH := \"".len()..line.len() - 1];
    let mut editor = std::collections::BTreeSet::new();
    let mut characters = quoted.chars();
    while let Some(character) = characters.next() {
        if character != '\\' {
            editor.insert(character);
            continue;
        }
        assert_eq!(
            characters.next(),
            Some('u'),
            "only \\u escapes are expected"
        );
        let hex = characters.by_ref().take(4).collect::<String>();
        editor.insert(char::from_u32(u32::from_str_radix(&hex, 16).unwrap()).unwrap());
    }
    assert_eq!(editor.len(), 128);
    let valid = |character: char| {
        providence_core::codecs::inspect_classic_text(&character.to_string(), None).valid
    };
    let core = (0x80u32..=0xffff)
        .filter_map(char::from_u32)
        .filter(|character| valid(*character))
        .collect::<std::collections::BTreeSet<_>>();
    assert_eq!(editor, core);
    // can_show accepts every code from 1 to 127 and nothing outside the Basic Multilingual Plane.
    for code in 0u32..0x80 {
        let character = char::from_u32(code).unwrap();
        assert_eq!(valid(character), code > 0, "U+{code:04X}");
    }
    assert!(!valid('\u{1F409}'));
}

#[test]
fn local_string_drafts_allocate_only_on_apply_and_are_strict_atomic_history_commands() {
    let mut session = EditorSession::new(demo_snapshot());
    let before = session.snapshot().clone();
    let allocation = dispatch_result(&mut session, "text.allocate", json!({})).unwrap();
    let id = allocation["nativeId"].clone();
    assert_eq!(session.snapshot(), &before);
    let mut draft =
        json!({"family":"message","nativeId":id,"expectedText":null,"text":"Café “new”"});
    dispatch_result(
        &mut session,
        "text.apply-draft",
        json!({"expectedRevision":0,"draft":draft}),
    )
    .unwrap();
    assert_eq!(session.revision(), Revision(1));
    let created = session.snapshot().clone();
    dispatch_result(&mut session, "history.undo", json!({"expectedRevision":1})).unwrap();
    assert_eq!(session.snapshot(), &before);
    dispatch_result(&mut session, "history.redo", json!({"expectedRevision":2})).unwrap();
    assert_eq!(session.snapshot(), &created);
    for text in ["🐉".into(), "a".repeat(256)] {
        draft["text"] = json!(text);
        assert!(
            dispatch_result(
                &mut session,
                "text.apply-draft",
                json!({"expectedRevision":3,"draft":draft})
            )
            .is_err()
        );
        assert_eq!(session.snapshot(), &created);
    }
    draft["expectedText"] = json!("incorrect baseline");
    draft["text"] = json!("Replacement");
    assert!(
        dispatch_result(
            &mut session,
            "text.apply-draft",
            json!({"expectedRevision":3,"draft":draft})
        )
        .is_err()
    );
    let mut fresh_snapshot = before.clone();
    fresh_snapshot.option_labels.clear();
    fresh_snapshot
        .classic_sources
        .retain(|source| source.native_path != "Data OD");
    let mut fresh = EditorSession::new(fresh_snapshot);
    assert!(dispatch_result(&mut fresh,"text.apply-draft",json!({"expectedRevision":0,"draft":{"family":"option-label","nativeId":0,"expectedText":null,"text":"Leave"}})).is_err());
}

#[test]
fn option_drafts_search_and_bounded_catalogs_keep_exact_ids() {
    use providence_core::model::{NativeRecordId, OptionLabelRecord, StableId};
    let mut snapshot = demo_snapshot();
    snapshot.option_labels = (0..300)
        .map(|id| OptionLabelRecord {
            identity: StableId(format!("option-label:{id}")),
            native_id: NativeRecordId(id),
            text: if id == 299 {
                "Café guard guard".into()
            } else {
                format!("Choice {id}")
            },
            authored: false,
        })
        .collect();
    let mut session = EditorSession::new(snapshot);
    let page = dispatch_result(
        &mut session,
        "option-label.list",
        json!({"offset":128,"limit":900}),
    )
    .unwrap();
    assert_eq!(page["items"].as_array().unwrap().len(), 128);
    assert_eq!(page["truncated"], true);
    let found = dispatch_result(
        &mut session,
        "text.find",
        json!({"family":"option-label","query":"GUARD"}),
    )
    .unwrap();
    assert_eq!(found["total"], 2);
    assert_eq!(found["next"]["nativeId"], 299);
    assert_eq!(found["next"]["characterIndex"], 5);
    let next = dispatch_result(
        &mut session,
        "text.find",
        json!({"family":"option-label","query":"guard","afterId":299,"afterCharacterIndex":5}),
    )
    .unwrap();
    assert_eq!(next["next"]["characterIndex"], 11);
    let empty =
        dispatch_result(&mut session, "text.find", json!({"query":"absent phrase"})).unwrap();
    assert_eq!(empty["next"], Value::Null);
    let before = session.snapshot().clone();
    let draft = json!({"family":"option-label","nativeId":300,"expectedText":null,"text":"New café choice"});
    dispatch_result(
        &mut session,
        "text.apply-draft",
        json!({"expectedRevision":0,"draft":draft}),
    )
    .unwrap();
    assert_eq!(session.snapshot().option_labels.len(), 301);
    dispatch_result(&mut session, "history.undo", json!({"expectedRevision":1})).unwrap();
    assert_eq!(session.snapshot(), &before);
    assert!(dispatch_result(&mut session,"text.apply-draft",json!({"expectedRevision":2,"draft":{"family":"option-label","nativeId":300,"expectedText":null,"text":"a".repeat(25)}})).is_err());
}
