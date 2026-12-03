use crate::request_params::{required_u64, required_value};
use providence_core::{
    model::*,
    session::{EditorSession, ExpectedRevisionCommand, Revision},
};
use serde_json::{Value, json};

pub(super) fn validate(
    session: &EditorSession,
    method: &str,
    params: &Value,
) -> Result<Value, String> {
    if required_u64(params, "expectedRevision")? != session.revision().0 {
        return Err("Scenario changed. Reload before continuing.".into());
    }
    let command = match method {
        "scenario-startup.validate" => providence_core::session::ScenarioAuthoringEdit::Startup {
            draft: serde_json::from_value(required_value(params, "startup")?.clone())
                .map_err(|error| error.to_string())?,
        }
        .into(),
        "scenario-restrictions.validate" => {
            providence_core::session::ScenarioAuthoringEdit::Restrictions {
                restrictions: serde_json::from_value(
                    required_value(params, "restrictions")?.clone(),
                )
                .map_err(|error| error.to_string())?,
            }
            .into()
        }
        "scenario-contact.validate" => {
            let draft = serde_json::from_value(required_value(params, "contact")?.clone())
                .map_err(|error| error.to_string())?;
            providence_core::session::ScenarioAuthoringEdit::Contact { draft }.into()
        }
        _ => return Err(format!("unknown validation method {method}")),
    };
    // A bounded section-only scratch session runs the canonical authoring validator.
    // Retained descriptors constrain ownership; source payloads and history stay outside the scratch session.
    let mut snapshot = ProjectSnapshot::new_authored(session.snapshot().project_id.clone());
    snapshot.campaign = session.snapshot().campaign.clone();
    snapshot.start_location = session.snapshot().start_location.clone();
    snapshot.startup_authoring = session.snapshot().startup_authoring.clone();
    snapshot.origin = session.snapshot().origin.clone();
    snapshot.classic_sources = session.snapshot().classic_sources.clone();
    snapshot.world.maps = validation_maps(session);
    let mut scratch = EditorSession::new(snapshot);
    let error = scratch
        .execute(ExpectedRevisionCommand {
            expected_revision: Revision(0),
            command,
        })
        .err()
        .map(|error| error.to_string());
    let (field, code) = error
        .as_deref()
        .and_then(|error| error_field(error, params))
        .unzip();
    Ok(
        json!({ "revision": session.revision(), "valid": error.is_none(), "error": error, "field": field, "code": code }),
    )
}

/// Names the draft field (in the editor's canonical field paths) and a stable problem code for a
/// scenario validation error, so the editor marks that field instead of parsing English. Every
/// sentence here is produced by the core and pinned by
/// `scenario_validation_errors_name_their_field`; anything else stays unclassified.
fn error_field(error: &str, params: &Value) -> Option<(&'static str, &'static str)> {
    // An empty marker filename fails the same portable-name rule; name it as empty.
    if error.contains("scenario startup name '' is not a portable single-file name") {
        return Some(("startup.markerFilename", "empty"));
    }
    // The marker filename is quoted inside this sentence and may itself contain ": ".
    if error.contains("scenario startup name '")
        && error.ends_with("' is not a portable single-file name")
    {
        return Some(("startup.markerFilename", "unportable"));
    }
    let reason = error.split_once(": ").map_or(error, |(_, reason)| reason);
    let named = match reason {
        "Scenario name cannot be empty." => ("startup.name", "empty"),
        "Marker filename conflicts with a reserved Classic file." => {
            ("startup.markerFilename", "reserved")
        }
        "Marker filename would overwrite another retained Classic file." => {
            ("startup.markerFilename", "in-use")
        }
        "Choose an existing land map for the startup location." => {
            ("startLocation.map", "missing-map")
        }
        // The name and the marker filename share this check; the name is checked first.
        "The runtime title must fit 255 MacRoman bytes." => {
            let name = params["startup"]["name"].as_str().unwrap_or_default();
            let field = if providence_core::codecs::encode_registration_title(name).is_err() {
                "startup.name"
            } else {
                "startup.markerFilename"
            };
            (field, "unstorable")
        }
        _ => return codec_field(reason).map(|field| (field, "unstorable")),
    };
    Some(named)
}

// Codec errors begin with their native field name (classic_scenario_startup.rs and
// classic_scenario_contact.rs Display implementations).
fn codec_field(reason: &str) -> Option<&'static str> {
    const FIELDS: [(&str, &str); 10] = [
        (
            "scenario startup creator user check ",
            "startup.creatorUserCheck",
        ),
        (
            "scenario startup restriction description ",
            "campaign.restrictions.description",
        ),
        ("Data CI contact.title ", "campaign.contact.title"),
        ("Data CI version ", "campaign.version"),
        ("Data CI contact.date ", "campaign.contact.date"),
        ("Data CI author ", "campaign.author"),
        ("Data CI contact.email ", "campaign.contact.email"),
        ("Data CI contact.web ", "campaign.contact.web"),
        ("Data CI contact.fee ", "campaign.contact.fee"),
        ("Data CI description ", "campaign.description"),
    ];
    FIELDS
        .iter()
        .find(|(prefix, _)| reason.starts_with(prefix))
        .map(|(_, field)| *field)
}

fn validation_maps(session: &EditorSession) -> Vec<MapLevel> {
    session
        .snapshot()
        .world
        .maps
        .iter()
        .map(|map| MapLevel {
            identity: map.identity.clone(),
            level_type: map.level_type,
            native_index: map.native_index,
            name: map.name.clone(),
            tiles: Vec::new(),
            runtime: None,
        })
        .collect()
}
