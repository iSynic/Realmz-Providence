use super::*;
use crate::codecs::{MONSTER_RECORD_BYTES, decode_monster_set};

/// Castle compares `traiter` bytes, so teams 1 and 2 are rival hostile sides
/// (getrange.c, checkforenemy.c, combat.c at 491816ad).
fn add_sides(snapshot: &mut ProjectSnapshot, normal: &[i8], mega: &[i8]) {
    for (path, set_id, sides) in [("Data MD", 0, normal), ("Data MD-1", -1, mega)] {
        if sides.is_empty() {
            continue;
        }
        let mut set =
            decode_monster_set(&vec![0; MONSTER_RECORD_BYTES * sides.len()], path, set_id);
        for (monster, side) in set.monsters.iter_mut().zip(sides) {
            monster.traitor = *side;
        }
        snapshot.monster_sets.push(set);
    }
}

fn content_sides(artifact: &RebuiltV3DocumentSetArtifact) -> Vec<(bool, serde_json::Value)> {
    let content: serde_json::Value =
        serde_json::from_slice(&artifact.content.canonical_json).unwrap();
    let mut monsters = content["monsters"].as_array().unwrap().clone();
    for set in content["monsterSets"].as_array().unwrap() {
        monsters.extend(set["monsters"].as_array().unwrap().iter().cloned());
    }
    monsters
        .iter()
        .map(|monster| {
            (
                monster["traitor"].as_bool().unwrap(),
                monster
                    .get("classicTraitor")
                    .cloned()
                    .unwrap_or(serde_json::Value::Null),
            )
        })
        .collect()
}

fn assert_schema(artifact: &RebuiltV3DocumentSetArtifact, version: u8, hash: &str) {
    assert_eq!(artifact.manifest.manifest.schema_version, version);
    assert_eq!(artifact.manifest.manifest.schema_hash, hash);
    for bytes in [
        &artifact.content.canonical_json,
        &artifact.world.canonical_json,
        &artifact.scenario_json,
        &artifact.asset_index_json,
    ] {
        assert_eq!(
            serde_json::from_slice::<serde_json::Value>(bytes).unwrap()["schemaVersion"],
            version
        );
    }
}

#[test]
fn rival_hostile_teams_publish_exact_sides_on_every_monster_in_schema_v9() {
    for imported in [false, true] {
        let mut snapshot = snapshot();
        if imported {
            snapshot.origin = ProjectOrigin::Imported {
                compatibility_annex: BlobId(format!("sha256:{}", "a".repeat(64))),
            };
        }
        add_sides(&mut snapshot, &[0, 1, 2], &[-1]);
        let artifact = compile_rebuilt_document_set(&snapshot, &compiler(), &[]).unwrap();
        assert_schema(&artifact, 9, crate::rebuilt::REBUILT_V9_SCHEMA_SHA256);
        assert_eq!(
            content_sides(&artifact),
            [
                (false, 0.into()),
                (true, 1.into()),
                (true, 2.into()),
                (true, (-1).into())
            ],
            "imported {imported}"
        );
    }
}

#[test]
fn party_and_single_hostile_sides_keep_the_earlier_schema_bytes() {
    let mut snapshot = snapshot();
    add_sides(&mut snapshot, &[0, 1, 1], &[0]);
    let artifact = compile_rebuilt_document_set(&snapshot, &compiler(), &[]).unwrap();
    assert_schema(&artifact, 6, crate::rebuilt::REBUILT_V6_SCHEMA_SHA256);
    assert_eq!(
        content_sides(&artifact),
        [
            (false, serde_json::Value::Null),
            (true, serde_json::Value::Null),
            (true, serde_json::Value::Null),
            (false, serde_json::Value::Null)
        ]
    );
    assert!(!String::from_utf8_lossy(&artifact.content.canonical_json).contains("classicTraitor"));
}

#[test]
fn imported_finalization_carries_rival_teams_into_v9_with_native_facts() {
    let (mut snapshot, raw) = v7_slots_fixture();
    // Data MD stores the side as the signed byte at offset 8 of each 210-byte row.
    let mut monsters = vec![0; MONSTER_RECORD_BYTES * 2];
    monsters[8] = 1;
    monsters[MONSTER_RECORD_BYTES + 8] = 2;
    snapshot
        .monster_sets
        .push(decode_monster_set(&monsters, "Data MD", 0));
    snapshot
        .classic_sources
        .push(crate::model::ClassicSourceBlob {
            native_path: "Data MD".into(),
            blob: BlobId(format!("sha256:{}", sha256_hex(&monsters))),
            byte_length: monsters.len() as u64,
        });
    let media_path = add_media(&mut snapshot);
    let inputs = [RebuiltV3FileInput {
        path: &media_path,
        bytes: MEDIA,
    }];
    let application = application_media_for(&snapshot);
    let mut artifact = compile_rebuilt_v3_document_set_with_application(
        &snapshot,
        &application,
        &compiler(),
        &inputs,
    )
    .unwrap();
    let originals = BTreeMap::from([("Data ED".into(), raw), ("Data MD".into(), monsters)]);
    finalize_rebuilt_v7_document_set(&mut artifact, &snapshot, &compiler(), &originals, &inputs)
        .unwrap();
    assert_schema(&artifact, 9, crate::rebuilt::REBUILT_V9_SCHEMA_SHA256);
    assert!(artifact.content.document.classic_records.is_some());
    assert_eq!(
        content_sides(&artifact),
        [(true, 1.into()), (true, 2.into())]
    );
}

#[test]
fn rival_teams_promote_a_phase3_package_to_the_v9_superset() {
    let mut snapshot = snapshot();
    snapshot.authoring_target = crate::model::AuthoringTarget::RebuiltEnhanced;
    snapshot.status_effects.push(
        serde_json::from_value(serde_json::json!({
            "id": format!("scenario.{}.effect.bear_form", snapshot.project_id.0),
            "name": "Bear Form"
        }))
        .unwrap(),
    );
    let phase3 = compile_rebuilt_document_set(&snapshot, &compiler(), &[]).unwrap();
    assert_schema(&phase3, 8, crate::rebuilt::REBUILT_V8_SCHEMA_SHA256);
    add_sides(&mut snapshot, &[1, 2], &[]);
    let artifact = compile_rebuilt_document_set(&snapshot, &compiler(), &[]).unwrap();
    assert_schema(&artifact, 9, crate::rebuilt::REBUILT_V9_SCHEMA_SHA256);
    assert!(
        artifact
            .manifest
            .manifest
            .capabilities
            .iter()
            .any(|capability| capability == "realmz.scenario.status-effects-v1")
    );
    assert_eq!(
        artifact
            .content
            .document
            .status_effects
            .as_ref()
            .unwrap()
            .len(),
        1
    );
    assert_eq!(
        content_sides(&artifact),
        [(true, 1.into()), (true, 2.into())]
    );
}
