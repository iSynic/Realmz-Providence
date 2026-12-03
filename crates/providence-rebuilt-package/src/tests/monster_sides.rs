use super::*;
use providence_core::codecs::{MONSTER_RECORD_BYTES, decode_monster_set};
use providence_core::rebuilt::{
    REBUILT_V9_SCHEMA_SHA256, compile_rebuilt_v8_manifest, compile_rebuilt_v9_manifest,
    project_rebuilt_monster_catalog,
};

/// Monster rows projected from Data MD sides; teams 1 and 2 are rival hostile teams in Castle.
fn monsters(sides: &[i8]) -> Value {
    let mut snapshot = snapshot();
    let mut set = decode_monster_set(&vec![0; MONSTER_RECORD_BYTES * sides.len()], "Data MD", 0);
    for (monster, side) in set.monsters.iter_mut().zip(sides) {
        monster.traitor = *side;
    }
    snapshot.monster_sets.push(set);
    serde_json::to_value(project_rebuilt_monster_catalog(&snapshot).unwrap().monsters).unwrap()
}

fn inspect(
    version: u8,
    monsters: Value,
) -> Result<RebuiltV3ArchiveInspection, RebuiltV3ArchiveError> {
    let mut documents = reimportable_documents();
    for (_, bytes) in &mut documents {
        let mut document: Value = serde_json::from_slice(bytes).unwrap();
        document["schemaVersion"] = json!(version);
        if document["kind"] == "realmz2.world" {
            for map in document["maps"].as_array_mut().unwrap() {
                let cells = map["width"].as_u64().unwrap() * map["height"].as_u64().unwrap();
                map["classicTileValues"] = json!(vec![0i16; cells as usize]);
            }
        }
        if document["kind"] == "realmz2.content" {
            document["monsters"] = monsters.clone();
        }
        *bytes = serde_json::to_vec(&document).unwrap();
    }
    let files = borrowed_files(&documents);
    let compile = if version == 9 {
        compile_rebuilt_v9_manifest
    } else {
        compile_rebuilt_v8_manifest
    };
    let manifest = compile(&snapshot(), &compiler(), &[], &files).unwrap();
    let bytes = write_rebuilt_v3_archive(Cursor::new(Vec::new()), &manifest, &files)
        .unwrap()
        .into_inner();
    inspect_rebuilt_v3_archive(Cursor::new(bytes))
}

fn rejected(result: Result<RebuiltV3ArchiveInspection, RebuiltV3ArchiveError>) -> bool {
    matches!(
        result,
        Err(RebuiltV3ArchiveError::InvalidDocument { path, reason })
            if path == "content.json" && reason.contains("outside schema")
    )
}

#[test]
fn v9_archive_keeps_rival_hostile_teams_and_rejects_sides_outside_their_schema() {
    let teams = monsters(&[0, 1, 2]);
    let inspected = inspect(9, teams.clone()).expect("v9 archive with rival teams");
    assert_eq!(inspected.manifest.schema_hash, REBUILT_V9_SCHEMA_SHA256);
    assert_eq!(
        inspected
            .content
            .monsters
            .iter()
            .map(|monster| (monster.traitor, monster.classic_traitor))
            .collect::<Vec<_>>(),
        [(false, Some(0)), (true, Some(1)), (true, Some(2))]
    );

    assert!(
        rejected(inspect(8, teams.clone())),
        "v8 cannot carry exact sides"
    );
    let one_foe_side = monsters(&[0, 1]);
    assert!(inspect(8, one_foe_side.clone()).is_ok());
    assert!(
        rejected(inspect(9, one_foe_side)),
        "v9 requires every exact side"
    );
    let mut disagreeing = teams;
    disagreeing[2]["traitor"] = json!(false);
    assert!(
        rejected(inspect(9, disagreeing)),
        "boolean must follow the side"
    );
}
