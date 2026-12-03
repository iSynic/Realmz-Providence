use serde_json::{Value, json};

pub(crate) fn domain(message: String) -> Value {
    let prefix = message.split_once(':').map(|(code, _)| code).unwrap_or("");
    let code = match prefix {
        "revision-conflict"
        | "invalid-input"
        | "adapter-incompatible"
        | "adapter-unavailable"
        | "host-startup-failed"
        | "host-attach-failed"
        | "host-incompatible"
        | "host-authentication"
        | "session-stale"
        | "draft-active"
        | "history-confirmation-required"
        | "edits-paused"
        | "native-sync-required"
        | "native-sync-pending"
        | "preview-expired"
        | "application-support-changed"
        | "paint-resource-changed"
        | "record-base-changed"
        | "timeline-base-changed"
        | "file-access"
        | "import-baseline-required"
        | "step-context-conflict"
        | "capability-unavailable"
        | "operation-conflict"
        | "operation-unresolved"
        | "operation-reconciled"
        | "outcome-unknown"
        | "change-cursor-expired"
        | "change-set-allocation-too-large"
        | "export-artifact-changed"
        | "export-output-exists"
        | "export-replacement-restore-blocked"
        | "output-exists" => prefix,
        _ if message.starts_with("refusing to overwrite existing") => "output-exists",
        _ => "authoring-error",
    };
    json!({"code":code,"message":message,"requiresReopen":code=="outcome-unknown"})
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stale_record_bases_keep_their_code() {
        let staged = domain("record-base-changed:message:1\nThis record was changed.".into());
        assert_eq!(staged["code"], "record-base-changed");
        let direct = crate::server::unpack(providence_session_client::Response {
            id: 1,
            ok: false,
            result: None,
            error: Some("This record was changed by another client.".into()),
            outcome_unknown: None,
            error_detail: Some(json!({"code":"record-base-changed","recordId":"message:1"})),
        })
        .unwrap_err();
        assert!(direct.starts_with("record-base-changed: "), "{direct}");
        assert!(direct.ends_with("(message:1)"), "{direct}");
        assert_eq!(domain(direct)["code"], "record-base-changed");
    }
}
