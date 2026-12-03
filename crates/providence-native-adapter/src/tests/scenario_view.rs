use crate::{scenario_view, transport::serve_io};
use providence_core::model::ProjectOrigin;
use providence_storage::ProjectStore;
use serde_json::{Value, json};
use std::{fs, io::Cursor, path::Path};
use tempfile::tempdir;

fn application_data() -> String {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../godot/bundled/realmz-reference")
        .to_string_lossy()
        .into_owned()
}

fn ask(
    session: &mut providence_core::session::EditorSession,
    store: &ProjectStore,
    method: &str,
    params: Value,
) -> Value {
    let request = json!({"id":1,"method":method,"params":params}).to_string() + "\n";
    let mut output = Vec::new();
    serve_io(session, Some(store), Cursor::new(request), &mut output).unwrap();
    serde_json::from_slice(&output).unwrap()
}

#[test]
fn viewed_scenario_reads_like_an_import_and_refuses_every_change() {
    let root = tempdir().unwrap();
    let source = super::source_annex_refresh::fixture::write_inventory_source(root.path());
    let before = fs::read(source.join("Data LD")).unwrap();
    let scratch = root.path().join("view");
    let (mut session, store) =
        scenario_view::import_locked(&source, &scratch, Some(&application_data())).unwrap();

    assert!(session.is_read_only());
    assert!(matches!(
        session.snapshot().origin,
        ProjectOrigin::Imported { .. }
    ));
    assert!(!session.snapshot().world.maps.is_empty());
    let described = ask(&mut session, &store, "session.describe", json!({}));
    assert_eq!(described["ok"], true, "{described}");
    assert_eq!(described["result"]["readOnly"], true);
    let maps = ask(&mut session, &store, "map.list", json!({}));
    assert_eq!(maps["ok"], true, "{maps}");

    let revision = session.revision();
    let truth = session.snapshot().clone();
    for (method, params) in [
        (
            "message.create",
            json!({"expectedRevision": revision, "text": "No"}),
        ),
        ("history.undo", json!({"expectedRevision": revision})),
        ("project.save", json!({})),
        (
            "project.export-snapshot",
            json!({"path": root.path().join("snapshot.json")}),
        ),
        ("project.save-as", json!({"path": root.path().join("copy")})),
        (
            "project.import-classic-scenario",
            json!({"expectedRevision": revision, "directory": source,
                "applicationDataDirectory": application_data()}),
        ),
        (
            "project.compile-rebuilt-package",
            json!({"expectedRevision": revision, "path": root.path().join("out.realmz2")}),
        ),
    ] {
        let response = ask(&mut session, &store, method, params);
        assert_eq!(response["ok"], false, "{method}: {response}");
        assert!(
            response["error"]
                .as_str()
                .unwrap()
                .starts_with("read-only:"),
            "{method}: {response}"
        );
    }
    assert_eq!(session.revision(), revision);
    assert_eq!(session.snapshot(), &truth);
    assert!(!root.path().join("copy").exists());
    assert!(!root.path().join("out.realmz2").exists());
    assert!(!root.path().join("snapshot.json").exists());
    assert_eq!(fs::read(source.join("Data LD")).unwrap(), before);
    assert!(!source.join("project.providence.json").exists());
}

#[test]
fn view_refuses_a_project_folder_and_a_used_scratch_directory() {
    let root = tempdir().unwrap();
    let source = super::source_annex_refresh::fixture::write_inventory_source(root.path());
    let scratch = root.path().join("view");
    fs::create_dir(&scratch).unwrap();
    fs::write(scratch.join("keep.txt"), b"mine").unwrap();
    let error = scenario_view::import_locked(&source, &scratch, Some(&application_data()))
        .err()
        .unwrap();
    assert!(
        error.starts_with("could not prepare the scenario view"),
        "{error}"
    );
    assert_eq!(fs::read(scratch.join("keep.txt")).unwrap(), b"mine");

    fs::write(source.join("project.providence.json"), b"{}").unwrap();
    let error = scenario_view::import_locked(&source, &root.path().join("other"), None)
        .err()
        .unwrap();
    assert!(error.contains("Use Open Project instead"), "{error}");
    assert!(!root.path().join("other").exists());
}

#[test]
fn ordinary_sessions_are_never_refused_by_the_view_gate() {
    let session = providence_core::session::EditorSession::new(crate::demo::demo_snapshot());
    for method in ["project.save", "message.create", "history.undo"] {
        assert!(scenario_view::refusal(&session, method).is_none());
    }
}
