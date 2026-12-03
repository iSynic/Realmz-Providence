//! Per-cell view flags for a land terrain change, so the editor can patch its
//! Secrets, Combat Clearing and line-of-sight overlays without reopening the map.

use providence_core::model::{MapCoordinate, MapLevel};
use providence_core::session::EditorSession;
use serde_json::{Value, json};
use std::collections::BTreeSet;

/// Sets `blocksLos`, `secret`, `hiddenPath` and `combatClearing` on each cell with `x` and `y`.
pub(crate) fn attach(cells: &mut [Value], session: &EditorSession, map: &MapLevel) {
    let coordinates = |cells: Vec<MapCoordinate>| -> BTreeSet<_> {
        cells.into_iter().map(|cell| (cell.x, cell.y)).collect()
    };
    let blockers = coordinates(providence_core::map_editor_preview::blocking_cells(
        session.snapshot(),
        map,
    ));
    let overlays = providence_core::map_view_overlays::project(session.snapshot(), map);
    let secrets = coordinates(overlays.secret_cells);
    let hidden_paths = coordinates(overlays.hidden_path_cells);
    let clearings = coordinates(overlays.combat_clearing_cells);
    for cell in cells {
        let key = (
            cell["x"].as_u64().unwrap_or_default() as u8,
            cell["y"].as_u64().unwrap_or_default() as u8,
        );
        cell["blocksLos"] = json!(blockers.contains(&key));
        cell["secret"] = json!(secrets.contains(&key));
        cell["hiddenPath"] = json!(hidden_paths.contains(&key));
        cell["combatClearing"] = json!(clearings.contains(&key));
    }
}

/// The flags for `positions` on a land map, or an empty list for any other map.
pub(crate) fn for_positions(
    session: &EditorSession,
    map: &MapLevel,
    positions: impl IntoIterator<Item = (u8, u8)>,
) -> Value {
    if map.level_type != providence_core::model::LevelType::Land {
        return json!([]);
    }
    let mut cells: Vec<Value> = positions
        .into_iter()
        .map(|(x, y)| json!({"x": x, "y": y}))
        .collect();
    attach(&mut cells, session, map);
    json!(cells)
}
