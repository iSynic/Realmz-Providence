use super::{
    ActionAuthoringProjection, ActionFormDescribeQuery, ActionSemanticInventoryField,
    ActionTargetKind, AuthoringModeControl, DescribedActionField, FormChoice, FormControl,
};
use crate::codecs::ACTION_POINTS_PER_LEVEL;
use crate::model::ProjectSnapshot;

const DISABLED: i16 = 0;
const ENABLED: i16 = 1;
const IMPORTED: i16 = 2;
// The range's map choice. A dungeon range stores its record numbers negated,
// since EC3's sign selects the map (FD-SCENARIO-030).
const LAND: i16 = ENABLED;
const DUNGEON: i16 = 3;
const RANGE: &str = "actionPointRange";
const MAX_ACTION_POINT: i16 = ACTION_POINTS_PER_LEVEL as i16 - 1;

pub(super) fn resolve(
    query: &ActionFormDescribeQuery,
) -> Result<ActionAuthoringProjection, String> {
    validate_keys(query)?;
    let mut result = ActionAuthoringProjection {
        resolved_values: query.values.clone(),
        ..Default::default()
    };
    // The single target's meaning depends on whether a range is written, so the
    // range resolves first while the controls keep their visible order.
    let range = resolve_range(query, &mut result)?;
    let single = resolve_single(query, &mut result)?;
    result.controls.extend([single, range]);
    resolve_activation(query, &mut result)?;
    Ok(result)
}

fn has_range(result: &ActionAuthoringProjection) -> bool {
    ["rangeStartWithSign", "rangeEnd"]
        .iter()
        .any(|key| result.resolved_values.get(*key).copied().unwrap_or(0) != 0)
}

fn validate_keys(query: &ActionFormDescribeQuery) -> Result<(), String> {
    let valid_mode = |key: &str| matches!(key, "singleTarget" | RANGE | "activationState");
    let valid_selection = |key: &str| {
        matches!(
            key,
            "level" | "singleTrigger" | "percent" | "rangeStartWithSign" | "rangeEnd"
        )
    };
    if query
        .context
        .authoring
        .modes
        .keys()
        .any(|key| !valid_mode(key))
        || query
            .context
            .authoring
            .selections
            .keys()
            .any(|key| !valid_selection(key))
    {
        return Err("Unknown Change Action Point State authoring control.".into());
    }
    Ok(())
}

// With no range, word 1 zero names Action Point 0 in Rebuilt (FD-SCENARIO-029);
// with a range it means "no single target".
fn resolve_single(
    query: &ActionFormDescribeQuery,
    result: &mut ActionAuthoringProjection,
) -> Result<AuthoringModeControl, String> {
    let imported = value(query, "singleTrigger");
    let imported_range = value(query, "rangeStartWithSign") != 0 || value(query, "rangeEnd") != 0;
    let inferred = match imported {
        0 if imported_range => DISABLED,
        0..=MAX_ACTION_POINT => ENABLED,
        _ => IMPORTED,
    };
    let explicit = query.context.authoring.modes.get("singleTarget").copied();
    let mode = explicit.unwrap_or(inferred);
    require_supported_mode(mode, explicit, "Single target")?;
    let selected = selection(query, "singleTrigger").unwrap_or(imported);
    let resolved = match mode {
        DISABLED => 0,
        ENABLED => selected,
        _ => imported,
    };
    let range = has_range(result);
    let lowest = if range { 1 } else { 0 };
    if mode == ENABLED
        && (explicit.is_some() || selection(query, "singleTrigger").is_some())
        && !(lowest..=MAX_ACTION_POINT).contains(&resolved)
    {
        result.errors.push(format!(
            "Select an Action Point from {lowest} through {MAX_ACTION_POINT} for the single target."
        ));
    }
    if mode == DISABLED && !range {
        result.errors.push(
            "Choose a single Action Point or a range. A step with neither changes Action Point 0."
                .into(),
        );
    }
    result
        .resolved_values
        .insert("singleTrigger".into(), resolved);
    Ok(toggle_control(
        "singleTarget",
        "Single Action Point",
        mode,
        &["singleTrigger"],
        imported_display(mode, imported),
    ))
}

fn resolve_range(
    query: &ActionFormDescribeQuery,
    result: &mut ActionAuthoringProjection,
) -> Result<AuthoringModeControl, String> {
    let low = value(query, "rangeStartWithSign");
    let high = value(query, "rangeEnd");
    let explicit = query.context.authoring.modes.get(RANGE).copied();
    if explicit.is_some_and(|mode| !matches!(mode, DISABLED | LAND | DUNGEON)) {
        return Err("Action Point Range must be Do not change, Land or Dungeon.".into());
    }
    let mode = explicit.unwrap_or_else(|| inferred_range(low, high));
    // The fields show record numbers; the map choice supplies the stored sign.
    let selected_low = selection(query, "rangeStartWithSign").unwrap_or(low.saturating_abs());
    let selected_high = selection(query, "rangeEnd").unwrap_or(high.saturating_abs());
    let (resolved_low, resolved_high) = match mode {
        DISABLED => (0, 0),
        LAND => (selected_low, selected_high),
        DUNGEON => (
            selected_low.saturating_neg(),
            selected_high.saturating_neg(),
        ),
        _ => (low, high),
    };
    if matches!(mode, LAND | DUNGEON)
        && (explicit.is_some()
            || selection(query, "rangeStartWithSign").is_some()
            || selection(query, "rangeEnd").is_some())
        && (!(1..=MAX_ACTION_POINT).contains(&selected_low)
            || !(selected_low..=MAX_ACTION_POINT).contains(&selected_high))
    {
        result.errors.push(format!(
            "Select an inclusive Action Point range from 1 through {MAX_ACTION_POINT}."
        ));
    }
    result
        .resolved_values
        .insert("rangeStartWithSign".into(), resolved_low);
    result
        .resolved_values
        .insert("rangeEnd".into(), resolved_high);
    let display = if mode == IMPORTED {
        // Other encodings stay exact and are described by the records they change.
        let records = super::trigger_mutation_targets::range_records(low, high);
        let summary = super::trigger_mutation_targets::describe_records(&records, low < 0);
        format!("Changes {summary}. The authored values {low} and {high} are kept as written.")
    } else {
        String::new()
    };
    Ok(range_control(mode, display))
}

fn inferred_range(low: i16, high: i16) -> i16 {
    if low == 0 && high == 0 {
        DISABLED
    } else if (1..=MAX_ACTION_POINT).contains(&low) && (low..=MAX_ACTION_POINT).contains(&high) {
        LAND
    } else if (-MAX_ACTION_POINT..=-1).contains(&low) && (-MAX_ACTION_POINT..=low).contains(&high) {
        DUNGEON
    } else {
        IMPORTED
    }
}

fn range_control(mode: i16, display: String) -> AuthoringModeControl {
    let fields = ["rangeStartWithSign", "rangeEnd"];
    AuthoringModeControl {
        key: RANGE.into(),
        label: "Action Point Range".into(),
        value: mode,
        choices: vec![
            choice(DISABLED, "Do not change"),
            choice(LAND, "Land Action Points"),
            choice(DUNGEON, "Dungeon Action Points"),
        ],
        member_fields: fields.iter().map(|field| (*field).into()).collect(),
        active_fields: if mode == DISABLED {
            Vec::new()
        } else {
            fields.iter().map(|field| (*field).into()).collect()
        },
        display,
    }
}

fn resolve_activation(
    query: &ActionFormDescribeQuery,
    result: &mut ActionAuthoringProjection,
) -> Result<(), String> {
    let imported = value(query, "percent");
    let inferred = match imported {
        i16::MIN..=-1 => DISABLED,
        0..=100 => ENABLED,
        _ => IMPORTED,
    };
    let explicit = query
        .context
        .authoring
        .modes
        .get("activationState")
        .copied();
    let mode = explicit.unwrap_or(inferred);
    require_supported_mode(mode, explicit, "Activation")?;
    let selected = selection(query, "percent").unwrap_or(imported);
    let resolved = match mode {
        DISABLED if explicit.is_some() => -1,
        DISABLED => imported,
        ENABLED => selected,
        _ => imported,
    };
    if mode == ENABLED
        && (explicit.is_some() || selection(query, "percent").is_some())
        && !(0..=100).contains(&resolved)
    {
        result
            .errors
            .push("Activation chance must be between 0 and 100 percent.".into());
    }
    result.resolved_values.insert("percent".into(), resolved);
    result.controls.push(AuthoringModeControl {
        key: "activationState".into(),
        label: "New State".into(),
        value: mode,
        choices: vec![
            choice(ENABLED, "Set activation chance"),
            choice(DISABLED, "Disable"),
        ],
        member_fields: vec!["percent".into()],
        active_fields: if mode == ENABLED {
            vec!["percent".into()]
        } else {
            Vec::new()
        },
        display: imported_display(mode, imported),
    });
    Ok(())
}

fn require_supported_mode(mode: i16, explicit: Option<i16>, label: &str) -> Result<(), String> {
    if explicit.is_some() && !matches!(mode, DISABLED | ENABLED) {
        return Err(format!("{label} must be Disabled or Enabled."));
    }
    Ok(())
}

fn toggle_control(
    key: &str,
    label: &str,
    mode: i16,
    fields: &[&str],
    display: String,
) -> AuthoringModeControl {
    AuthoringModeControl {
        key: key.into(),
        label: label.into(),
        value: mode,
        choices: vec![choice(DISABLED, "Do not change"), choice(ENABLED, "Change")],
        member_fields: fields.iter().map(|field| (*field).into()).collect(),
        active_fields: if matches!(mode, ENABLED | IMPORTED) {
            fields.iter().map(|field| (*field).into()).collect()
        } else {
            Vec::new()
        },
        display,
    }
}

fn imported_display(mode: i16, imported: i16) -> String {
    if mode == IMPORTED {
        format!("Imported encoding {imported} is retained unchanged.")
    } else {
        String::new()
    }
}

fn value(query: &ActionFormDescribeQuery, key: &str) -> i16 {
    query.values.get(key).copied().unwrap_or(0)
}

fn selection(query: &ActionFormDescribeQuery, key: &str) -> Option<i16> {
    query.context.authoring.selections.get(key).copied()
}

fn choice(value: i16, label: &str) -> FormChoice {
    FormChoice {
        value,
        label: label.into(),
    }
}

pub(super) fn decorate(
    _snapshot: &ProjectSnapshot,
    _query: &ActionFormDescribeQuery,
    projection: &ActionAuthoringProjection,
    fields: &mut [DescribedActionField],
) {
    let mode = |key: &str| {
        projection
            .controls
            .iter()
            .find(|control| control.key == key)
            .map(|control| control.value)
    };
    if let Some(field) = fields.iter_mut().find(|field| field.key == "level") {
        field.label = "Target Map".into();
        field.minimum = 0;
    }
    let single_minimum = if has_range(projection) { 1 } else { 0 };
    decorate_action_point(
        fields,
        "singleTrigger",
        mode("singleTarget"),
        single_minimum,
    );
    let range = match mode(RANGE) {
        Some(LAND | DUNGEON) => Some(ENABLED),
        other => other,
    };
    for key in ["rangeStartWithSign", "rangeEnd"] {
        decorate_action_point(fields, key, range, 1);
        if range != Some(ENABLED) {
            continue;
        }
        if let Some(field) = fields.iter_mut().find(|field| field.key == key) {
            field.value = field.value.saturating_abs();
            if let Some(preview) = field.preview.as_mut() {
                preview.value = field.value;
            }
        }
    }
    if let Some(field) = fields.iter_mut().find(|field| field.key == "percent") {
        field.special_values.clear();
        if mode("activationState") == Some(ENABLED) {
            field.minimum = 0;
            field.maximum = 100;
        }
    }
}

fn decorate_action_point(
    fields: &mut [DescribedActionField],
    key: &str,
    mode: Option<i16>,
    minimum: i16,
) {
    let Some(field) = fields.iter_mut().find(|field| field.key == key) else {
        return;
    };
    field.minimum = minimum;
    field.maximum = MAX_ACTION_POINT;
    field.special_values.clear();
    if mode == Some(ENABLED) {
        field.control = FormControl::Target;
        field.target_kind = Some(ActionTargetKind::SameMapActionPoint);
    } else if mode == Some(IMPORTED) {
        field.control = FormControl::Integer;
        field.target_kind = None;
        field.preview = None;
    }
}

pub(super) fn field_presentation(field: &ActionSemanticInventoryField) -> (String, String) {
    match field.index {
        0 => (
            "Target Map".into(),
            "Map containing the Action Points whose activation chance will change. A range chooses land or dungeon; without one, the step uses its own kind of map.".into(),
        ),
        1 => (
            "Single Action Point".into(),
            "Individual Action Point on the target map. With no range, 0 means Action Point 0; with a range, 0 means no single Action Point.".into(),
        ),
        2 => (
            "Activation Chance".into(),
            "New chance from 0 through 100 percent, or choose Disable.".into(),
        ),
        3 => (
            "Range Start".into(),
            "First Action Point record number in the inclusive range. A dungeon range stores its record numbers as negative values.".into(),
        ),
        4 => (
            "Range End".into(),
            "Last Action Point record number in the inclusive range.".into(),
        ),
        _ => (field.label.clone(), field.help.clone()),
    }
}
