use super::*;

/// Castle treats Monster sides 1 and 2 as rival hostile teams; the published package must
/// keep both exact bytes rather than only "not the party's side".
#[test]
fn imported_export_keeps_rival_hostile_teams_through_save_reopen_and_v9_inspection() {
    let root = tempfile::tempdir().unwrap();
    let (store, mut session, _) = source_fixture(root.path(), true);
    let mut revision = session.revision().0;
    for (native_id, side) in [(0, 1), (1, 2)] {
        stored_request(
            &mut session,
            &store,
            "monster.create",
            json!({"expectedRevision":revision,"setId":0,"nativeId":native_id}),
        );
        revision += 1;
        let mut monster = session
            .snapshot()
            .monster_sets
            .iter()
            .find(|set| set.set_id == 0)
            .and_then(|set| set.monsters.iter().find(|m| m.native_id.0 == native_id))
            .cloned()
            .unwrap();
        monster.traitor = side;
        stored_request(
            &mut session,
            &store,
            "monster.update",
            json!({"expectedRevision":revision,"setId":0,"monster":monster}),
        );
        revision += 1;
    }
    dispatch_result_with_store(&mut session, Some(&store), "project.save", json!({})).unwrap();
    let project = store.root().to_path_buf();
    drop(session);
    drop(store);
    let (store, mut reopened) = ProjectStore::open_session(&project).unwrap();
    let path = root.path().join("teams.realmz2");
    dispatch_result_with_store(
        &mut reopened,
        Some(&store),
        "project.compile-rebuilt-package",
        json!({"path":path,"minimumEngineVersion":"0.1.0"}),
    )
    .unwrap();
    let inspected = inspect_rebuilt_v3_archive(Cursor::new(fs::read(&path).unwrap())).unwrap();
    assert_eq!(inspected.manifest.schema_version, 9);
    assert_eq!(
        inspected.manifest.schema_hash,
        providence_core::rebuilt::REBUILT_V9_SCHEMA_SHA256
    );
    assert!(inspected.content.classic_records.is_some());
    let sides = inspected
        .content
        .monsters
        .iter()
        .map(|monster| (monster.classic_id, monster.traitor, monster.classic_traitor))
        .collect::<Vec<_>>();
    assert_eq!(sides, [(0, true, Some(1)), (1, true, Some(2))]);
}
