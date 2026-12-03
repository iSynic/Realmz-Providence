//! Headless CLI commands for inspecting the Safe Scenario Action host catalog
//! and checking Safe Scenario Actions in a project or snapshot.

use providence_core::safe_script::{host_catalog_descriptors, validate_all_scenario_actions};
use providence_core::snapshot::from_json;
use serde_json::json;
use std::fs;
use std::path::Path;
use std::process::ExitCode;

pub fn print_host_catalog() -> ExitCode {
    let payload = json!({
        "operations": host_catalog_descriptors(),
    });
    match serde_json::to_string_pretty(&payload) {
        Ok(text) => {
            println!("{text}");
            ExitCode::SUCCESS
        }
        Err(error) => {
            eprintln!("failed to serialize host catalog: {error}");
            ExitCode::FAILURE
        }
    }
}

pub fn check_scripts(path: &Path) -> ExitCode {
    let raw = match fs::read_to_string(path) {
        Ok(content) => content,
        Err(error) => {
            eprintln!("failed to read {}: {error}", path.display());
            return ExitCode::FAILURE;
        }
    };
    let snapshot = match from_json(&raw) {
        Ok(snapshot) => snapshot,
        Err(error) => {
            eprintln!("failed to decode snapshot {}: {error}", path.display());
            return ExitCode::FAILURE;
        }
    };
    match validate_all_scenario_actions(&snapshot) {
        Ok(checked) => {
            let summary = json!({
                "ok": true,
                "authoringTarget": snapshot.authoring_target,
                "actionCount": checked.len(),
                "stateVariableCount": snapshot.state_definitions.len(),
                "enhancedTimelineCount": snapshot.enhanced_timelines.len(),
            });
            println!(
                "{}",
                serde_json::to_string_pretty(&summary).unwrap_or_default()
            );
            ExitCode::SUCCESS
        }
        Err(diagnostics) => {
            let summary = json!({
                "ok": false,
                "diagnostics": diagnostics,
            });
            println!(
                "{}",
                serde_json::to_string_pretty(&summary).unwrap_or_default()
            );
            ExitCode::FAILURE
        }
    }
}
