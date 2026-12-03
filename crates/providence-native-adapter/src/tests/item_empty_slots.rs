use crate::dispatch_result;
use providence_core::{
    codecs::new_scenario_item_definition,
    model::{BlobId, ProjectSnapshot, SourcedScenarioItemRule, StableId},
    session::EditorSession,
};
use serde_json::json;

fn scenario_rule(
    record_index: u16,
    edit: impl FnOnce(&mut providence_core::model::ItemRuleDefinition),
) -> SourcedScenarioItemRule {
    let mut definition = new_scenario_item_definition(record_index).unwrap();
    edit(&mut definition);
    SourcedScenarioItemRule {
        record_index,
        source: format!("Data NI record {record_index}"),
        source_blob: BlobId("binary".into()),
        text_source_blob: None,
        definition,
    }
}

#[test]
fn item_list_flags_only_whole_zero_records_as_empty_slots_and_counts_facets() {
    let mut snapshot = ProjectSnapshot::new_authored(StableId("empty-slots".into()));
    snapshot.scenario_item_rules = vec![
        scenario_rule(0, |item| item.name = "Barrow Seal Key".into()),
        scenario_rule(1, |_| {}),
        // No name, type, artwork or cost, but authored weight: not an empty slot.
        scenario_rule(2, |item| item.weight = 3),
        scenario_rule(3, |item| item.description = "Unnamed draft".into()),
    ];
    let mut session = EditorSession::new(snapshot);
    let listed = dispatch_result(
        &mut session,
        "item.list",
        json!({"scope": "scenario", "limit": 8}),
    )
    .unwrap();
    let flags = listed["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|row| row["emptySlot"].as_bool().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(flags, [false, true, false, false]);
    assert_eq!(listed["total"], 4);
    assert_eq!(listed["facets"]["scope"]["scenario"], 3);
    assert_eq!(listed["facets"]["emptyScope"]["scenario"], 1);
    assert_eq!(listed["facets"]["category"]["supply"], 3);
    assert_eq!(listed["facets"]["emptyCategory"]["supply"], 1);
    assert_eq!(listed["facets"]["category"]["weapon"], 0);

    let pool = dispatch_result(
        &mut session,
        "item.list",
        json!({"excludeEmptySlots": true, "limit": 8}),
    )
    .unwrap();
    assert_eq!(pool["total"], 3);
    assert!(
        pool["items"]
            .as_array()
            .unwrap()
            .iter()
            .all(|row| row["emptySlot"] == false)
    );

    let other_category =
        dispatch_result(&mut session, "item.list", json!({"category": "weapon"})).unwrap();
    assert_eq!(other_category["total"], 0);
    assert_eq!(other_category["facets"]["scope"]["all"], 0);
    assert_eq!(other_category["facets"]["category"]["supply"], 3);
}

#[test]
fn item_list_keeps_rows_whose_only_data_is_in_unprojected_source_bytes() {
    let temporary = tempfile::tempdir().unwrap();
    let mut snapshot = ProjectSnapshot::new_authored(StableId("hidden-bytes".into()));
    let store = providence_storage::ProjectStore::create(temporary.path(), &snapshot).unwrap();
    let mut binary = vec![0u8; providence_core::codecs::ITEM_RECORD_BYTES * 200];
    // Record 1 carries data only in bytes 56..70, which the definition does not project.
    binary[100 + 56..100 + 70].fill(0xa5);
    let blob = store.put_blob(&binary).unwrap();
    snapshot.scenario_item_rules = (0..3)
        .map(|index| {
            let mut rule = scenario_rule(index, |_| {});
            rule.source_blob = blob.clone();
            rule
        })
        .collect();
    let mut session = EditorSession::new(snapshot);
    let listed = crate::dispatch_result_with_store(
        &mut session,
        Some(&store),
        "item.list",
        json!({"scope": "scenario", "limit": 8}),
    )
    .unwrap();
    let flags = listed["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|row| row["emptySlot"].as_bool().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(flags, [true, false, true]);
    assert_eq!(listed["facets"]["emptyScope"]["scenario"], 2);
}

#[test]
fn a_blank_new_item_applied_from_allocation_is_never_an_empty_slot() {
    let temporary = tempfile::tempdir().unwrap();
    let snapshot = ProjectSnapshot::new_authored(StableId("blank-new-item".into()));
    let store = providence_storage::ProjectStore::create(temporary.path(), &snapshot).unwrap();
    let mut session = EditorSession::new(snapshot);
    let allocation = crate::dispatch_result_with_store(
        &mut session,
        Some(&store),
        "item.allocation.review",
        json!({"expectedRevision": 0}),
    )
    .unwrap();
    let draft = allocation["allocation"]["draft"].clone();
    assert_eq!(draft["definition"]["name"], "New item");
    crate::dispatch_result_with_store(
        &mut session,
        Some(&store),
        "item.draft.apply",
        json!({"expectedRevision": 0, "operationId": "b".repeat(64), "draft": draft}),
    )
    .unwrap();
    let identity = draft["definition"]["id"].as_str().unwrap();
    let pool = crate::dispatch_result_with_store(
        &mut session,
        Some(&store),
        "item.list",
        json!({"excludeEmptySlots": true, "scope": "scenario", "limit": 128}),
    )
    .unwrap();
    let row = pool["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["identity"] == identity)
        .expect("the applied + New item stays listed");
    assert_eq!(row["emptySlot"], false);
}

#[test]
fn an_unreadable_retained_source_keeps_zero_rows_out_of_the_empty_group() {
    let temporary = tempfile::tempdir().unwrap();
    let mut snapshot = ProjectSnapshot::new_authored(StableId("unreadable-source".into()));
    let store = providence_storage::ProjectStore::create(temporary.path(), &snapshot).unwrap();
    let missing = BlobId(format!("sha256:{}", "e".repeat(64)));
    snapshot.scenario_item_rules = (0..2)
        .map(|index| {
            let mut rule = scenario_rule(index, |_| {});
            rule.source_blob = missing.clone();
            rule
        })
        .collect();
    let mut session = EditorSession::new(snapshot);
    let listed = crate::dispatch_result_with_store(
        &mut session,
        Some(&store),
        "item.list",
        json!({"scope": "scenario", "limit": 8}),
    )
    .unwrap();
    let rows = listed["items"].as_array().unwrap();
    assert_eq!(rows.len(), 2);
    assert!(rows.iter().all(|row| row["emptySlot"] == false));
    assert_eq!(listed["facets"]["emptyScope"]["scenario"], 0);
    assert_eq!(listed["retainedSource"], "unreadable");
}

#[test]
fn a_cached_source_is_not_served_to_a_store_that_lacks_the_blob() {
    let first = tempfile::tempdir().unwrap();
    let second = tempfile::tempdir().unwrap();
    let mut snapshot = ProjectSnapshot::new_authored(StableId("cached-source".into()));
    let owner = providence_storage::ProjectStore::create(first.path(), &snapshot).unwrap();
    let other = providence_storage::ProjectStore::create(second.path(), &snapshot).unwrap();
    // A distinct byte keeps this blob apart from every other test's cache entry.
    let mut binary = vec![0u8; providence_core::codecs::ITEM_RECORD_BYTES * 3];
    let last = binary.len() - 1;
    binary[last] = 0x5c;
    let blob = owner.put_blob(&binary).unwrap();
    snapshot.scenario_item_rules = (0..2)
        .map(|index| {
            let mut rule = scenario_rule(index, |_| {});
            rule.source_blob = blob.clone();
            rule
        })
        .collect();
    let mut session = EditorSession::new(snapshot);
    let params = json!({"scope": "scenario", "limit": 8});
    let owned =
        crate::dispatch_result_with_store(&mut session, Some(&owner), "item.list", params.clone())
            .unwrap();
    assert_eq!(owned["retainedSource"], "retained");
    assert_eq!(owned["facets"]["emptyScope"]["scenario"], 2);
    let elsewhere =
        crate::dispatch_result_with_store(&mut session, Some(&other), "item.list", params).unwrap();
    assert_eq!(elsewhere["retainedSource"], "unreadable");
    assert_eq!(elsewhere["facets"]["emptyScope"]["scenario"], 0);
}
