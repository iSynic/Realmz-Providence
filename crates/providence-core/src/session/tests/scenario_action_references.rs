use super::*;
use crate::codecs::{
    BATTLE_RECORD_BYTES, MONSTER_RECORD_BYTES, decode_battles, decode_monster_set, decode_shops,
    decode_treasures,
};
use crate::session::reference_targets::reference_target_identity;
use serde_json::json;

const SCENARIO_ACTION: &str = "scenario-action:wyrm_vault";

fn scenario_action_content_snapshot() -> ProjectSnapshot {
    let mut snapshot = ProjectSnapshot::new_authored(StableId("wyrm-vault".into()));
    snapshot.battles = decode_battles(&vec![0; BATTLE_RECORD_BYTES * 13]).records;
    snapshot.treasures = decode_treasures(&vec![0; TREASURE_RECORD_BYTES * 5]).records;
    snapshot.shops = decode_shops(&vec![0; SHOP_RECORD_BYTES * 4]).records;
    snapshot.messages.push(ScenarioMessage {
        identity: StableId("message:36".into()),
        native_id: NativeRecordId(36),
        text: "The vault opens.".into(),
        authored: true,
    });
    snapshot.monster_sets.push(decode_monster_set(
        &vec![0; MONSTER_RECORD_BYTES * 3],
        "Data MD",
        0,
    ));
    let content = |kind: &str, target: &str| json!({"kind": "content-ref", "reference": {"kind": kind, "target": target}});
    snapshot.scenario_actions.push(
        serde_json::from_value(json!({
            "id": "wyrm_vault",
            "name": "Wyrm Vault",
            "body": [
                {"kind": "operation", "operation": "start_battle",
                 "arguments": {"battle": content("battle", "battle:12")}},
                {"kind": "operation", "operation": "grant_treasure",
                 "arguments": {"treasure": content("treasure", "treasure:4")}},
                {"kind": "operation", "operation": "open_shop",
                 "arguments": {"shop": content("shop", "shop:3")}},
                {"kind": "operation", "operation": "show_message",
                 "arguments": {"message": content("message", "message:36")}},
                {"kind": "operation", "operation": "set_quest",
                 "arguments": {"questId": content("quest", "quest:7")}},
                {"kind": "operation", "operation": "add_ally",
                 "arguments": {"monster": content("monster", "monster:0:2")}}
            ]
        }))
        .expect("scenario action"),
    );
    snapshot
}

#[test]
fn scenario_action_content_references_share_classic_targets() {
    let session = EditorSession::new(scenario_action_content_snapshot());
    let references = session.references();
    let action_uses = |kind: TargetKind, target_id: &str| {
        references
            .iter()
            .filter(|reference| {
                reference.source.0 == SCENARIO_ACTION
                    && reference.target_kind == kind
                    && reference.target_id == target_id
            })
            .collect::<Vec<_>>()
    };

    for (kind, target_id, identity) in [
        (TargetKind::Battle, "12", "battle:12"),
        (TargetKind::Treasure, "4", "treasure:4"),
        (TargetKind::Shop, "3", "shop:3"),
        (TargetKind::Message, "36", "message:36"),
        (TargetKind::QuestFlag, "7", "quest:7"),
        (TargetKind::Monster, "monster:0:2", "monster:0:2"),
    ] {
        let uses = action_uses(kind.clone(), target_id);
        assert_eq!(uses.len(), 1, "{kind:?} {target_id} Find Uses");
        assert_eq!(uses[0].resolution, ResolutionState::Resolved);
        assert_eq!(reference_target_identity(uses[0]).0, identity);
    }

    let battle_uses = session.battle_uses(NativeRecordId(12));
    assert_eq!(battle_uses.len(), 1);
    assert_eq!(battle_uses[0].source.0, SCENARIO_ACTION);

    let discovery = session.discovery();
    for identity in ["battle:12", "treasure:4", "shop:3", "message:36"] {
        let record = discovery.record(identity).expect("discovery record");
        let callers = discovery.incoming_record(record);
        assert!(
            callers.iter().any(|link| link.source == SCENARIO_ACTION),
            "{identity} Used By"
        );
    }
}
