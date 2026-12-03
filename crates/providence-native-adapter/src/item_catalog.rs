//! Bounded authoring inventory, with application Stock kept outside the project.
use crate::{request_params::required_string, stock_items::StockItems};
use providence_core::{
    codecs::ITEM_RECORD_BYTES,
    model::{BlobId, ItemRuleDefinition, ProjectSnapshot, StableId},
    references::TargetKind,
    session::EditorSession,
};
use providence_storage::ProjectStore;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    path::PathBuf,
    sync::{Arc, Mutex},
};

pub(crate) fn dispatch(
    session: &mut EditorSession,
    store: Option<&ProjectStore>,
    stock: Option<&StockItems>,
    method: &str,
    params: Value,
) -> Result<Value, String> {
    match method {
        "item.list" => list(session, store, stock, &params),
        "item.open" => open(session, stock, &params),
        "item.recovery.read" => Ok(
            json!({"revision": session.revision(), "canUndo": !session.undo_history().is_empty(), "canRedo": !session.redo_history().is_empty()}),
        ),
        _ => Err(format!("unknown item catalog command {method}")),
    }
}

pub(crate) fn definition_hash(definition: &ItemRuleDefinition) -> String {
    format!(
        "sha256:{:x}",
        Sha256::digest(serde_json::to_vec(definition).expect("Item definition serializes"))
    )
}

fn definitions<'a>(
    snapshot: &'a ProjectSnapshot,
    stock: Option<&'a StockItems>,
) -> BTreeMap<i16, (&'a ItemRuleDefinition, &'static str, Option<u16>)> {
    let mut rows = snapshot
        .item_rules
        .iter()
        .map(|rule| {
            (
                rule.definition.classic_id,
                (&rule.definition, "standard", None),
            )
        })
        .collect::<BTreeMap<_, _>>();
    if let Some(stock) = stock {
        for definition in &stock.definitions {
            rows.insert(definition.classic_id, (definition, "standard", None));
        }
    }
    for rule in &snapshot.scenario_item_rules {
        rows.insert(
            rule.definition.classic_id,
            (&rule.definition, "scenario", Some(rule.record_index)),
        );
    }
    rows
}

fn list(
    session: &EditorSession,
    store: Option<&ProjectStore>,
    stock: Option<&StockItems>,
    params: &Value,
) -> Result<Value, String> {
    let (scope, category) = filters(params)?;
    let query = params
        .get("query")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .trim()
        .to_lowercase();
    let requested_offset = params.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
    let limit = params
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(8)
        .clamp(1, 128) as usize;
    let diagnostics = session.diagnostics();
    let use_counts = item_use_counts(session);
    let exclude_empty = params["excludeEmptySlots"].as_bool() == Some(true);
    let retained = retained_scenario_binary(session, store);
    let searched = definitions(session.snapshot(), stock)
        .into_values()
        .filter(|(item, source, _)| matches_query(item, source, &query))
        .map(|(item, source, record)| {
            (item, source, record, is_empty_slot(item, record, &retained))
        })
        .collect::<Vec<_>>();
    let facets = facets(&searched, scope, category);
    let rows = searched
        .into_iter()
        .filter(|(item, source, _, empty)| {
            (scope == "all" || *source == scope)
                && in_category(item.classic_id, category)
                && !(exclude_empty && *empty)
        })
        .collect::<Vec<_>>();
    let total = rows.len();
    let offset = params
        .get("seekIdentity")
        .and_then(Value::as_str)
        .and_then(|identity| {
            rows.iter()
                .position(|(item, _, _, _)| item.id.0 == identity)
        })
        .map_or(requested_offset, |index| index / limit * limit);
    let items = rows.into_iter().skip(offset).take(limit).map(|(item, source, record, empty)|
        json!({"identity": item.id, "classicId": item.classic_id, "recordIndex": record, "emptySlot": empty,
            "name": item.name, "unidentifiedName": item.unidentified_name, "scope": source,
            "editable": source == "scenario", "itemType": item.item_type, "iconId": item.icon_id,
            "cost": item.cost, "usedBy": use_counts.get(&item.id.0).copied().unwrap_or_default(),
            "problems": diagnostics.iter().filter(|row| row.entity.as_ref() == Some(&item.id)).count()}))
        .collect::<Vec<_>>();
    let stock_available = stock.is_some() || !session.snapshot().item_rules.is_empty();
    Ok(
        json!({"revision": session.revision(), "items": items, "offset": offset, "limit": limit,
        "total": total, "facets": facets, "truncated": offset.saturating_add(limit) < total, "stockAvailable": stock_available,
        "retainedSource": retained.state(),
        "stockReason": if stock_available { "" } else { "Configure the bundled application item catalog to browse Stock." }}),
    )
}

fn item_use_counts(session: &EditorSession) -> BTreeMap<String, usize> {
    let mut use_counts = BTreeMap::<String, usize>::new();
    for row in session
        .references()
        .iter()
        .filter(|row| row.target_kind == TargetKind::Item)
    {
        *use_counts.entry(row.target_id.clone()).or_default() += 1;
    }
    use_counts
}

/// The retained Data NI source behind the scenario rows. The definition does not project
/// every byte (56..70 among them), so emptiness is also judged on the source row, and a
/// retained blob that cannot be read keeps every row out of the empty-slot group.
enum RetainedSource {
    Absent,
    Unreadable,
    Bytes(Arc<[u8]>),
}

impl RetainedSource {
    fn state(&self) -> &'static str {
        match self {
            Self::Absent => "absent",
            Self::Unreadable => "unreadable",
            Self::Bytes(_) => "retained",
        }
    }
}

/// Blobs are content-addressed, so the last read stays valid for its ID across revisions
/// and a list request after an ordinary edit does not re-read the file. The key includes
/// the store, so another project never sees bytes its own store cannot read.
/// The store root, the blob read from it and its bytes.
type RetainedEntry = (PathBuf, BlobId, Arc<[u8]>);

static RETAINED_CACHE: Mutex<Option<RetainedEntry>> = Mutex::new(None);

fn retained_scenario_binary(
    session: &EditorSession,
    store: Option<&ProjectStore>,
) -> RetainedSource {
    let (Some(rule), Some(store)) = (session.snapshot().scenario_item_rules.first(), store) else {
        return RetainedSource::Absent;
    };
    let blob = &rule.source_blob;
    let mut cache = RETAINED_CACHE
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if let Some((_, _, bytes)) = cache
        .as_ref()
        .filter(|(root, cached, _)| root == store.root() && cached == blob)
    {
        return RetainedSource::Bytes(bytes.clone());
    }
    match store.read_blob(blob) {
        Ok(bytes) => {
            let bytes: Arc<[u8]> = bytes.into();
            *cache = Some((store.root().to_path_buf(), blob.clone(), bytes.clone()));
            RetainedSource::Bytes(bytes)
        }
        Err(_) => RetainedSource::Unreadable,
    }
}

/// A scenario slot is empty only when its whole definition equals the zero Data NI record
/// and, where source bytes are retained, its source row is zero apart from its own Classic ID.
fn is_empty_slot(item: &ItemRuleDefinition, record: Option<u16>, source: &RetainedSource) -> bool {
    let Some(index) = record else { return false };
    let zero_definition = providence_core::codecs::new_scenario_item_definition(index)
        .is_ok_and(|zero| zero == *item);
    let start = usize::from(index) * ITEM_RECORD_BYTES;
    zero_definition
        && match source {
            RetainedSource::Absent => true,
            RetainedSource::Unreadable => false,
            RetainedSource::Bytes(bytes) => bytes
                .get(start..start + ITEM_RECORD_BYTES)
                .is_some_and(|row| {
                    let stored_id = i16::from_be_bytes([row[2], row[3]]);
                    (stored_id == 0 || stored_id == item.classic_id)
                        && row
                            .iter()
                            .enumerate()
                            .all(|(offset, byte)| (2..4).contains(&offset) || *byte == 0)
                }),
        }
}

type ListedRow<'a> = (&'a ItemRuleDefinition, &'static str, Option<u16>, bool);

/// Filter totals over the searched rows: sources within the chosen category, categories
/// within the chosen source. Empty slots are counted apart from authored records.
fn facets(rows: &[ListedRow<'_>], scope: &str, category: &str) -> Value {
    const CATEGORIES: [&str; 5] = ["weapon", "armor", "accessory", "magic", "supply"];
    let mut counts = BTreeMap::<String, usize>::new();
    for (item, source, _, empty) in rows {
        let prefix = if *empty { "empty" } else { "items" };
        if in_category(item.classic_id, category) {
            *counts.entry(format!("{prefix}.scope.all")).or_default() += 1;
            *counts
                .entry(format!("{prefix}.scope.{source}"))
                .or_default() += 1;
        }
        if scope == "all" || *source == scope {
            *counts.entry(format!("{prefix}.category.all")).or_default() += 1;
            if let Some(name) = CATEGORIES
                .iter()
                .find(|name| in_category(item.classic_id, name))
            {
                *counts
                    .entry(format!("{prefix}.category.{name}"))
                    .or_default() += 1;
            }
        }
    }
    let group = |prefix: &str, kind: &str, names: &[&str]| -> Value {
        names
            .iter()
            .map(|name| {
                let count = counts
                    .get(&format!("{prefix}.{kind}.{name}"))
                    .copied()
                    .unwrap_or(0);
                ((*name).to_string(), json!(count))
            })
            .collect::<serde_json::Map<_, _>>()
            .into()
    };
    let categories = ["all", "weapon", "armor", "accessory", "magic", "supply"];
    let scopes = ["all", "scenario", "standard"];
    json!({
        "scope": group("items", "scope", &scopes),
        "category": group("items", "category", &categories),
        "emptyScope": group("empty", "scope", &scopes),
        "emptyCategory": group("empty", "category", &categories),
    })
}

fn filters(params: &Value) -> Result<(&str, &str), String> {
    let scope = params.get("scope").and_then(Value::as_str).unwrap_or("all");
    let category = params
        .get("category")
        .and_then(Value::as_str)
        .unwrap_or("all");
    if !["all", "standard", "scenario"].contains(&scope) {
        return Err(
            "item scope must be all, standard, or scenario; choose All, Scenario or Stock.".into(),
        );
    }
    if !["all", "weapon", "armor", "accessory", "magic", "supply"].contains(&category) {
        return Err("item category must be all, weapon, armor, accessory, magic, or supply; choose a category or All Items.".into());
    }
    Ok((scope, category))
}

fn matches_query(item: &ItemRuleDefinition, scope: &str, query: &str) -> bool {
    query.is_empty()
        || format!(
            "{} {} {} {} {} {} {}",
            item.classic_id,
            item.name,
            item.unidentified_name,
            item.description,
            item.item_type,
            scope,
            category_name(item.classic_id)
        )
        .to_lowercase()
        .contains(query)
}

fn category_name(id: i16) -> &'static str {
    match id {
        1..=199 => "Weapons",
        200..=399 => "Armor",
        400..=599 => "Accessories",
        600..=799 => "Magic",
        _ => "Supplies Special",
    }
}

fn in_category(id: i16, category: &str) -> bool {
    category == "all"
        || matches!(
            (category, id),
            ("weapon", 1..=199)
                | ("armor", 200..=399)
                | ("accessory", 400..=599)
                | ("magic", 600..=799)
                | ("supply", 800..=999)
        )
}

fn open(
    session: &EditorSession,
    stock: Option<&StockItems>,
    params: &Value,
) -> Result<Value, String> {
    let identity = StableId(required_string(params, "identity")?);
    let rows = definitions(session.snapshot(), stock);
    let (item, scope, record) = rows
        .values()
        .find(|(item, _, _)| item.id == identity)
        .ok_or_else(|| format!("Item {} is no longer available.", identity.0))?;
    let references = session.references();
    let used_by = references
        .iter()
        .filter(|row| row.target_kind == TargetKind::Item && row.target_id == identity.0)
        .collect::<Vec<_>>();
    let outgoing = references
        .iter()
        .filter(|row| row.source == identity)
        .collect::<Vec<_>>();
    let diagnostics = session
        .diagnostics()
        .into_iter()
        .filter(|row| row.entity.as_ref() == Some(&identity))
        .collect::<Vec<_>>();
    let fingerprint = source_fingerprint(session.snapshot(), stock, &identity, scope);
    Ok(
        json!({"revision": session.revision(), "item": item, "scope": scope,
        "editable": *scope == "scenario", "recordIndex": record,
        "textFeedback": providence_core::codecs::inspect_item_text(item),
        "effects": providence_core::item_reference_catalog::describe_item_effects(item),
        "referenceLabels": reference_labels(session.snapshot(), &rows, item),
        "source": {"nativePath": if *scope == "scenario" { format!("Data NI record {}", record.unwrap()) }
            else { format!("Data ID record {}", item.classic_id) }, "binaryRetained": true, "textRetained": true},
        "copySource": {"identity": identity, "scope": scope, "catalogFingerprint": fingerprint,
            "definitionHash": definition_hash(item)},
        "references": outgoing.into_iter().take(64).collect::<Vec<_>>(),
        "usedBy": used_by.iter().take(64).collect::<Vec<_>>(), "usedByTotal": used_by.len(),
        "usedByTruncated": used_by.len() > 64,
        "diagnostics": diagnostics.iter().take(64).collect::<Vec<_>>(), "diagnosticsTotal": diagnostics.len()}),
    )
}

fn reference_labels(
    snapshot: &ProjectSnapshot,
    rows: &BTreeMap<i16, (&ItemRuleDefinition, &'static str, Option<u16>)>,
    item: &ItemRuleDefinition,
) -> Value {
    let mut labels = serde_json::Map::new();
    for (field, target) in [
        ("cursedItemId", &item.cursed_item_id),
        ("specificRaceId", &item.specific_race_id),
        ("specificCasteId", &item.specific_caste_id),
    ] {
        let Some(target) = target else { continue };
        let name = match field {
            "cursedItemId" => rows
                .values()
                .find(|(row, _, _)| row.id == *target)
                .map(|(row, _, _)| row.name.clone()),
            "specificRaceId" => snapshot
                .race_rules
                .iter()
                .find(|row| row.definition.id == *target)
                .map(|row| row.definition.name.clone()),
            _ => snapshot
                .caste_rules
                .iter()
                .find(|row| row.definition.id == *target)
                .map(|row| row.definition.name.clone()),
        };
        labels.insert(field.into(), json!({"identity": target, "label": name.map_or_else(|| format!("Unavailable · {}", target.0), |name| format!("{name} · {}", target.0))}));
    }
    Value::Object(labels)
}

fn source_fingerprint(
    snapshot: &ProjectSnapshot,
    stock: Option<&StockItems>,
    identity: &StableId,
    scope: &str,
) -> String {
    if scope == "standard" {
        if let Some(stock) = stock {
            return stock.fingerprint.clone();
        }
        return snapshot
            .item_rules
            .iter()
            .find(|rule| rule.definition.id == *identity)
            .map(|rule| format!("{}:{}", rule.source_blob.0, rule.text_source_blob.0))
            .unwrap_or_default();
    }
    snapshot
        .scenario_item_rules
        .iter()
        .find(|rule| rule.definition.id == *identity)
        .map(|rule| {
            format!(
                "{}:{}",
                rule.source_blob.0,
                rule.text_source_blob
                    .as_ref()
                    .map(|blob| blob.0.as_str())
                    .unwrap_or_default()
            )
        })
        .unwrap_or_default()
}
