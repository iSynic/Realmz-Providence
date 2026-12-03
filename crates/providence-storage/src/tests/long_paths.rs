use super::*;

/// A store root whose blob and manifest paths exceed Windows' 260-character
/// MAX_PATH, as happens for checkouts below long worktree directories.
fn long_root(temporary: &tempfile::TempDir, leaf: &str) -> PathBuf {
    let mut root = temporary.path().to_path_buf();
    while root.as_os_str().len() < 230 {
        root.push("deeply-nested-directory-segment");
    }
    root.join(leaf)
}

#[test]
fn stores_write_blobs_and_manifests_beyond_max_path() {
    let temporary = tempfile::tempdir().expect("temporary parent");

    let monster_root = long_root(&temporary, "monster");
    let (monsters, session) =
        MonsterLibraryStore::create(&monster_root, StableId("monster-library:long".into()))
            .expect("create Monster Library below a long root");
    let blob = monsters
        .put_blob(b"scrapbook")
        .expect("store long-path blob");
    assert!(monster_root.join("blobs/sha256").as_os_str().len() + 65 > 260);
    assert_eq!(monsters.read_blob(&blob).expect("read blob"), b"scrapbook");
    monsters
        .checkpoint_session(&session)
        .expect("rewrite catalog");

    let personal_root = long_root(&temporary, "personal");
    let personal = PersonalLibraryStore::create(&personal_root).expect("create personal library");
    let original = personal.put_original(b"portrait").expect("store original");
    assert_eq!(personal.read_original(&original).unwrap(), b"portrait");

    let project_root = long_root(&temporary, "project");
    let project =
        ProjectStore::create(&project_root, &snapshot("Long")).expect("create long project");
    let blob = project.put_blob(b"payload").expect("store project blob");
    assert_eq!(
        project.read_blob(&blob).expect("read project blob"),
        b"payload"
    );
    ProjectStore::open(&project_root).expect("reopen long project");
}
