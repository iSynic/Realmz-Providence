use crate::model::{ActionPoint, LevelType, ProjectSnapshot, StableId};

pub(super) fn action_point_id(point: &ActionPoint) -> StableId {
    let source = match point.level_type {
        LevelType::Land => "Data DD",
        LevelType::Dungeon => "Data DDD",
    };
    StableId(format!(
        "{source}:{}:{}",
        point.level_index, point.record_index
    ))
}

pub(super) fn action_point_program_id(point: &ActionPoint) -> StableId {
    StableId(format!("trigger:{}", action_point_id(point).0))
}

pub fn rebuilt_v3_action_point_owner<'a>(
    snapshot: &'a ProjectSnapshot,
    program_id: &StableId,
) -> Option<&'a ActionPoint> {
    snapshot
        .world
        .action_points
        .iter()
        .find(|point| action_point_program_id(point) == *program_id)
}

pub(super) fn extra_action_point_owner_id(native_id: u32) -> StableId {
    StableId(format!("Data ED3:macro:{native_id}"))
}

pub(crate) fn application_program_id(snapshot: &ProjectSnapshot, id: &StableId) -> StableId {
    if let Some(native_id) = id.0.strip_prefix("extra-action-point:")
        && let Ok(native_id) = native_id.parse::<u32>()
    {
        return StableId(format!("xap:{native_id}"));
    }
    if let Some(identity) = id.0.strip_prefix("trigger:")
        && let Some(point) = snapshot
            .world
            .action_points
            .iter()
            .find(|point| point.identity.0 == identity)
    {
        return action_point_program_id(point);
    }
    id.clone()
}

/// Maps any canonical editor or runtime owner ID on an `EnhancedProgramTimeline`
/// to its compiled `RebuiltV3ScenarioProgram.id` (`trigger:Data DD:...`,
/// `trigger:Data DDD:...`, `xap:<n>`, `simple:<n>:result:<0..3>`, or
/// `complex:<n>:result:<0..3>`). Never matches ambiguous bare numeric IDs.
pub(crate) fn resolve_enhanced_timeline_program_id(
    snapshot: &ProjectSnapshot,
    owner_id: &StableId,
) -> Option<StableId> {
    let raw = owner_id.0.as_str();
    if let Some(point) = snapshot
        .world
        .action_points
        .iter()
        .find(|point| point.identity == *owner_id)
    {
        return Some(action_point_program_id(point));
    }
    if raw.starts_with("trigger:Data DD:") || raw.starts_with("trigger:Data DDD:") {
        return Some(owner_id.clone());
    }
    if raw.starts_with("Data DD:") || raw.starts_with("Data DDD:") {
        return Some(StableId(format!("trigger:{raw}")));
    }
    if let Some(native_id) = raw
        .strip_prefix("extra-action-point:")
        .or_else(|| raw.strip_prefix("Data ED3:macro:"))
        .or_else(|| raw.strip_prefix("xap:"))
        && let Ok(native_id) = native_id.parse::<u32>()
    {
        return Some(StableId(format!("xap:{native_id}")));
    }
    for (prefix, compiled_prefix) in [
        ("simple-encounter:", "simple"),
        ("simple:", "simple"),
        ("complex-encounter:", "complex"),
        ("complex:", "complex"),
    ] {
        if let Some(rest) = raw.strip_prefix(prefix)
            && let Some((native_str, result_str)) = rest.split_once(":result:")
            && let (Ok(native_id), Ok(result_index)) =
                (native_str.parse::<u32>(), result_str.parse::<u8>())
            && result_index < 4
        {
            return Some(StableId(format!(
                "{compiled_prefix}:{native_id}:result:{result_index}"
            )));
        }
    }
    None
}

pub(crate) fn trigger_has_enhanced_timeline(
    snapshot: &ProjectSnapshot,
    trigger: &ActionPoint,
) -> bool {
    if snapshot.enhanced_timelines.is_empty() {
        return false;
    }
    let program_id = action_point_program_id(trigger);
    snapshot.enhanced_timelines.iter().any(|timeline| {
        !timeline.steps.is_empty()
            && resolve_enhanced_timeline_program_id(snapshot, &timeline.owner_id).as_ref()
                == Some(&program_id)
    })
}
