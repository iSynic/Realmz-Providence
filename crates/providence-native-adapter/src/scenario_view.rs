//! View Scenario: a Classic folder decoded into a caller-owned scratch store,
//! then locked. The scratch store exists only because import keeps source bytes
//! and media as blobs; it is never a project the author owns, saves or publishes.
use crate::{
    library_arguments::open_library_arguments,
    startup::{Startup, StartupError, StartupTiming},
};
use providence_core::{
    model::{ProjectSnapshot, StableId},
    session::EditorSession,
};
use providence_storage::ProjectStore;
use serde_json::json;
use std::{path::Path, time::Instant};

const REFUSAL: &str = "read-only: this scenario is open for viewing and cannot be changed, saved or published. Import it into a project to edit it.";

/// The core lock already rejects every command. This names the same refusal for
/// reviewed mutations and for store or filesystem effects that never reach it.
pub(crate) fn refusal(session: &EditorSession, method: &str) -> Option<String> {
    if !session.is_read_only() {
        return None;
    }
    let reviewed_mutation = providence_session_client::capabilities::by_method(method)
        .is_some_and(|capability| capability.mutation);
    let outside_session = matches!(
        method,
        "project.save" | "project.save-as" | "project.export-snapshot"
    ) || method.starts_with("project.compile-")
        || method.starts_with("project.import-")
        || (method.starts_with("export.") && method != "export.inspect-artifact")
        || method.starts_with("history.");
    (reviewed_mutation || outside_session).then(|| REFUSAL.to_string())
}

pub(crate) fn open(arguments: &mut impl Iterator<Item = String>) -> Result<Startup, StartupError> {
    let scenario = arguments.next().ok_or_else(|| {
        StartupError::usage("serve-scenario-view requires a Classic scenario directory".into())
    })?;
    let mut scratch = None;
    let mut application_data = None;
    let mut library_arguments = Vec::new();
    while let Some(option) = arguments.next() {
        let slot = match option.as_str() {
            "--scratch" => &mut scratch,
            "--application-data-directory" => &mut application_data,
            _ => {
                library_arguments.push(option);
                continue;
            }
        };
        *slot = Some(
            arguments
                .next()
                .filter(|value| !value.starts_with("--"))
                .ok_or_else(|| StartupError::usage(format!("{option} requires a directory")))?,
        );
    }
    let scratch = scratch.ok_or_else(|| {
        StartupError::usage("serve-scenario-view requires --scratch <new-directory>".into())
    })?;
    let started = Instant::now();
    let (session, store) = import_locked(
        Path::new(&scenario),
        Path::new(&scratch),
        application_data.as_deref(),
    )
    .map_err(StartupError::load)?;
    let project_open_ms = started.elapsed().as_secs_f64() * 1000.0;
    let started = Instant::now();
    let libraries =
        open_library_arguments(&mut library_arguments.into_iter()).map_err(StartupError::usage)?;
    Ok(Startup {
        session,
        store: Some(store),
        libraries,
        timing: StartupTiming {
            project_open_ms,
            libraries_open_ms: started.elapsed().as_secs_f64() * 1000.0,
            ..Default::default()
        },
    })
}

pub(crate) fn import_locked(
    scenario: &Path,
    scratch: &Path,
    application_data: Option<&str>,
) -> Result<(EditorSession, ProjectStore), String> {
    if scenario.join("project.providence.json").is_file() {
        return Err(format!(
            "{} is a Providence project, not a Classic scenario folder. Use Open Project instead.",
            scenario.display()
        ));
    }
    let name = scenario
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| "Classic scenario directory has no portable final name".to_string())?;
    let snapshot =
        ProjectSnapshot::new_authored(StableId(crate::scenario_conversion::campaign_id(name)));
    let store = ProjectStore::create_new(scratch, &snapshot)
        .map_err(|error| format!("could not prepare the scenario view: {error}"))?;
    let mut session = EditorSession::new(snapshot);
    let mut params = json!({"expectedRevision": session.revision().0, "directory": scenario});
    if let Some(directory) = application_data {
        params["applicationDataDirectory"] = json!(directory);
    }
    crate::scenario_import::import_classic_scenario(&mut session, Some(&store), params)
        .map_err(|error| format!("{name} could not be opened for viewing: {error}"))?;
    session.lock_read_only();
    Ok((session, store))
}
