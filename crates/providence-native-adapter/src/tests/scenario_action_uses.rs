use crate::dispatch_result;
use providence_core::codecs::{
    BATTLE_RECORD_BYTES, SHOP_RECORD_BYTES, TREASURE_RECORD_BYTES, decode_battles, decode_shops,
    decode_treasures,
};
use providence_core::model::{NativeRecordId, ProjectSnapshot, ScenarioMessage, StableId};
use providence_core::session::EditorSession;
use serde_json::json;

fn snapshot() -> ProjectSnapshot {
    let mut snapshot = ProjectSnapshot::new_authored(StableId("vault-uses".into()));
    snapshot.battles = decode_battles(&vec![0; BATTLE_RECORD_BYTES * 13]).records;
    snapshot.treasures = decode_treasures(&vec![0; TREASURE_RECORD_BYTES * 5]).records;
    snapshot.shops = decode_shops(&vec![0; SHOP_RECORD_BYTES * 4]).records;
    snapshot.messages.push(ScenarioMessage {
        identity: StableId("message:36".into()),
        native_id: NativeRecordId(36),
        text: "The vault opens.".into(),
        authored: true,
    });
    let content = |kind: &str, target: &str| json!({"kind": "content-ref", "reference": {"kind": kind, "target": target}});
    snapshot.scenario_actions.push(
        serde_json::from_value(json!({
            "id": "vault_door",
            "name": "Vault Door",
            "body": [
                {"kind": "operation", "operation": "start_battle",
                 "arguments": {"battle": content("battle", "battle:12")}},
                {"kind": "operation", "operation": "grant_treasure",
                 "arguments": {"treasure": content("treasure", "treasure:4")}},
                {"kind": "operation", "operation": "open_shop",
                 "arguments": {"shop": content("shop", "shop:3")}},
                {"kind": "operation", "operation": "show_message",
                 "arguments": {"message": content("message", "message:36")}}
            ]
        }))
        .expect("scenario action"),
    );
    snapshot
}

#[test]
fn reference_used_by_and_message_counts_include_scenario_action_uses() {
    let mut session = EditorSession::new(snapshot());
    for (kind, target_id) in [
        ("battle", "12"),
        ("treasure", "4"),
        ("shop", "3"),
        ("message", "36"),
    ] {
        let uses = dispatch_result(
            &mut session,
            "reference.used-by",
            json!({"targetKind": kind, "targetId": target_id}),
        )
        .expect("reference uses");
        assert_eq!(uses["total"], 1, "{kind} {target_id}");
        assert_eq!(uses["items"][0]["source"], "scenario-action:vault_door");
    }

    let message = dispatch_result(&mut session, "message.open", json!({"nativeId": 36}))
        .expect("open message");
    assert_eq!(message["usedByCount"], 1);
}
