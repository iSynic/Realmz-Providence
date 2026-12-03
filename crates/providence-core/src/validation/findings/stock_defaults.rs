use crate::{
    model::{ItemRuleDefinition, ProjectSnapshot, SpellDefinition, StableId},
    references::{ReferenceDescriptor, TargetKind},
    standard_record_callers::{StandardRecordCallers, copies_application_catalog},
};
use std::collections::{BTreeMap, BTreeSet};

/// Verified application definitions supplied by the caller, never portable authority.
#[derive(Clone, Copy, Default)]
pub struct StandardCatalog<'a> {
    pub items: &'a [ItemRuleDefinition],
    pub spells: &'a [SpellDefinition],
}

pub(super) fn unused_defaults(
    snapshot: &ProjectSnapshot,
    references: &[ReferenceDescriptor],
    stock: StandardCatalog<'_>,
) -> BTreeSet<StableId> {
    let callers = StandardRecordCallers::new(references);
    let items = stock
        .items
        .iter()
        .map(|row| (&row.id, row))
        .collect::<BTreeMap<_, _>>();
    let spells = stock
        .spells
        .iter()
        .map(|row| (&row.id, row))
        .collect::<BTreeMap<_, _>>();
    let mut unused = BTreeSet::new();
    // Explicit scenario imports and changed definitions remain actionable even
    // without callers. Only copied application defaults qualify here.
    if copies_application_catalog(snapshot, "Data ID") {
        for row in &snapshot.item_rules {
            let item = &row.definition;
            if items.get(&item.id).is_some_and(|stock| **stock == *item)
                && !callers.names(&TargetKind::Item, &item.id, item.classic_id)
            {
                unused.insert(item.id.clone());
            }
        }
    }
    if copies_application_catalog(snapshot, "Data S") {
        for row in &snapshot.standard_spells {
            let spell = &row.definition;
            if spells.get(&spell.id).is_some_and(|stock| **stock == *spell)
                && !callers.names(&TargetKind::Spell, &spell.id, spell.classic_id)
            {
                unused.insert(spell.id.clone());
            }
        }
    }
    unused
}

pub(super) fn is_dependency(finding: &super::Diagnostic, unused: &BTreeSet<StableId>) -> bool {
    matches!(
        finding.code.as_str(),
        "reference.extra-action-point.missing" | "reference.monster.missing"
    ) && finding
        .entity
        .as_ref()
        .is_some_and(|id| unused.contains(id))
}
