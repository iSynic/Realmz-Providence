//! Content-reference resolution and slug formatting for Safe Scenario Actions.
//!
//! Resolves both readable `Domain.slug` references and explicit `Domain(id)`
//! constructors against `ProjectSnapshot`, guaranteeing that canonical AST
//! truth stores stable target identities rather than fragile display names.

use crate::model::{
    ProjectSnapshot, SafeContentRef, SafeContentRefKind, StableId, qualified_status_effect_id,
};
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ContentRefResolution {
    Resolved(SafeContentRef),
    NotFound { suggestion: Option<String> },
    Ambiguous { candidates: Vec<u32> },
}

#[derive(Debug, Clone, Default)]
pub struct ContentNameIndex {
    campaign_id: String,
    by_id: BTreeMap<(SafeContentRefKind, u32), StableId>,
    id_by_target: BTreeMap<(SafeContentRefKind, StableId), u32>,
    slugs_by_kind: BTreeMap<SafeContentRefKind, BTreeMap<String, Vec<(u32, StableId)>>>,
    slug_by_target: BTreeMap<(SafeContentRefKind, StableId), String>,
    status_effect_by_key: BTreeMap<String, StableId>,
    map_by_id: BTreeMap<String, StableId>,
}

impl ContentNameIndex {
    pub fn from_snapshot(snapshot: &ProjectSnapshot) -> Self {
        let mut index = Self {
            campaign_id: snapshot.project_id.0.clone(),
            ..Self::default()
        };
        let descriptors: BTreeMap<&str, &str> = snapshot
            .script_descriptors
            .iter()
            .map(|entry| (entry.source.0.as_str(), entry.text.as_str()))
            .collect();

        for battle in &snapshot.battles {
            let label = descriptors.get(battle.identity.0.as_str()).copied();
            index.insert(
                SafeContentRefKind::Battle,
                battle.native_id.0,
                battle.identity.clone(),
                label,
            );
        }
        for treasure in &snapshot.treasures {
            let label = descriptors.get(treasure.identity.0.as_str()).copied();
            index.insert(
                SafeContentRefKind::Treasure,
                treasure.native_id.0,
                treasure.identity.clone(),
                label,
            );
        }
        for shop in &snapshot.shops {
            let label = descriptors.get(shop.identity.0.as_str()).copied();
            index.insert(
                SafeContentRefKind::Shop,
                shop.native_id.0,
                shop.identity.clone(),
                label,
            );
        }
        for item in &snapshot.item_rules {
            if let Ok(classic_id) = u32::try_from(item.definition.classic_id) {
                index.insert(
                    SafeContentRefKind::Item,
                    classic_id,
                    item.definition.id.clone(),
                    Some(item.definition.name.as_str()),
                );
            }
        }
        for item in &snapshot.scenario_item_rules {
            if let Ok(classic_id) = u32::try_from(item.definition.classic_id) {
                index.insert(
                    SafeContentRefKind::Item,
                    classic_id,
                    item.definition.id.clone(),
                    Some(item.definition.name.as_str()),
                );
            }
        }
        for spell in &snapshot.standard_spells {
            if let Ok(classic_id) = u32::try_from(spell.definition.classic_id) {
                index.insert(
                    SafeContentRefKind::Spell,
                    classic_id,
                    spell.definition.id.clone(),
                    Some(spell.definition.name.as_str()),
                );
            }
        }
        for spell in &snapshot.scenario_spells {
            if let Ok(classic_id) = u32::try_from(spell.definition.classic_id) {
                index.insert(
                    SafeContentRefKind::Spell,
                    classic_id,
                    spell.definition.id.clone(),
                    Some(spell.definition.name.as_str()),
                );
            }
        }
        if let Some(normal) = snapshot.monster_sets.iter().find(|set| set.set_id == 0) {
            for monster in &normal.monsters {
                index.insert(
                    SafeContentRefKind::Monster,
                    monster.native_id.0,
                    monster.identity.clone(),
                    Some(monster.display_name.as_str()),
                );
            }
        }
        for quest in &snapshot.quest_labels {
            index.insert(
                SafeContentRefKind::Quest,
                u32::from(quest.id),
                quest.identity(),
                Some(quest.label.as_str()),
            );
        }
        for message in &snapshot.messages {
            index.insert(
                SafeContentRefKind::Message,
                message.native_id.0,
                message.identity.clone(),
                None,
            );
        }
        for map in &snapshot.world.maps {
            index
                .map_by_id
                .insert(map.identity.0.clone(), map.identity.clone());
            index.insert(
                SafeContentRefKind::Map,
                map.native_index,
                map.identity.clone(),
                Some(map.name.as_str()),
            );
        }
        for (idx, effect) in snapshot.status_effects.iter().enumerate() {
            let qualified = qualified_status_effect_id(&snapshot.project_id, &effect.id);
            index
                .status_effect_by_key
                .insert(effect.id.0.clone(), effect.id.clone());
            index
                .status_effect_by_key
                .insert(qualified.0.clone(), effect.id.clone());
            if let Some(slug) = slugify_identifier(&effect.id.0) {
                index
                    .slugs_by_kind
                    .entry(SafeContentRefKind::StatusEffect)
                    .or_default()
                    .entry(slug.clone())
                    .or_default()
                    .push((idx as u32, effect.id.clone()));
                index
                    .slug_by_target
                    .insert((SafeContentRefKind::StatusEffect, effect.id.clone()), slug);
            } else if let Some(slug) = slugify_identifier(&effect.name) {
                index
                    .slugs_by_kind
                    .entry(SafeContentRefKind::StatusEffect)
                    .or_default()
                    .entry(slug.clone())
                    .or_default()
                    .push((idx as u32, effect.id.clone()));
                index
                    .slug_by_target
                    .insert((SafeContentRefKind::StatusEffect, effect.id.clone()), slug);
            }
        }
        index
    }

    fn insert(
        &mut self,
        kind: SafeContentRefKind,
        numeric_id: u32,
        target: StableId,
        label: Option<&str>,
    ) {
        self.by_id.insert((kind, numeric_id), target.clone());
        self.id_by_target.insert((kind, target.clone()), numeric_id);
        if let Some(slug) = label.and_then(slugify_identifier) {
            self.slugs_by_kind
                .entry(kind)
                .or_default()
                .entry(slug.clone())
                .or_default()
                .push((numeric_id, target.clone()));
            self.slug_by_target.insert((kind, target), slug);
        }
    }

    pub fn resolve_by_id(&self, kind: SafeContentRefKind, id: u32) -> ContentRefResolution {
        if let Some(target) = self.by_id.get(&(kind, id)) {
            return ContentRefResolution::Resolved(SafeContentRef {
                kind,
                target: target.clone(),
            });
        }
        if kind == SafeContentRefKind::Quest && (1..=126).contains(&id) {
            return ContentRefResolution::Resolved(SafeContentRef {
                kind,
                target: StableId(format!("quest:{id}")),
            });
        }
        ContentRefResolution::NotFound { suggestion: None }
    }

    pub fn resolve_by_string_id(&self, kind: SafeContentRefKind, id: &str) -> ContentRefResolution {
        if kind == SafeContentRefKind::StatusEffect {
            if let Some(target) = self.status_effect_by_key.get(id) {
                return ContentRefResolution::Resolved(SafeContentRef {
                    kind,
                    target: target.clone(),
                });
            }
            return ContentRefResolution::NotFound {
                suggestion: closest_match(id, self.status_effect_by_key.keys().map(String::as_str)),
            };
        }
        if kind == SafeContentRefKind::Map {
            if let Some(target) = self.map_by_id.get(id) {
                return ContentRefResolution::Resolved(SafeContentRef {
                    kind,
                    target: target.clone(),
                });
            }
            return ContentRefResolution::NotFound {
                suggestion: closest_match(id, self.map_by_id.keys().map(String::as_str)),
            };
        }
        ContentRefResolution::NotFound { suggestion: None }
    }

    pub fn resolve_by_slug(&self, kind: SafeContentRefKind, slug: &str) -> ContentRefResolution {
        let Some(table) = self.slugs_by_kind.get(&kind) else {
            return ContentRefResolution::NotFound { suggestion: None };
        };
        match table.get(slug) {
            Some(entries) if entries.len() == 1 => ContentRefResolution::Resolved(SafeContentRef {
                kind,
                target: entries[0].1.clone(),
            }),
            Some(entries) => ContentRefResolution::Ambiguous {
                candidates: entries.iter().map(|(id, _)| *id).collect(),
            },
            None => ContentRefResolution::NotFound {
                suggestion: closest_match(slug, table.keys().map(String::as_str)),
            },
        }
    }

    pub fn format_reference(&self, reference: &SafeContentRef) -> String {
        let domain = reference.kind.domain_name();
        if let Some(slug) = self
            .slug_by_target
            .get(&(reference.kind, reference.target.clone()))
            && let Some(table) = self.slugs_by_kind.get(&reference.kind)
            && table.get(slug).is_some_and(|entries| entries.len() == 1)
        {
            return format!("{domain}.{slug}");
        }
        if reference.kind == SafeContentRefKind::Map {
            return format!("{domain}(\"{}\")", reference.target.0);
        }
        if let Some(id) = self
            .id_by_target
            .get(&(reference.kind, reference.target.clone()))
        {
            return format!("{domain}({id})");
        }
        if let Some(id) = parse_trailing_number(&reference.target.0) {
            return format!("{domain}({id})");
        }
        format!("{domain}(\"{}\")", reference.target.0)
    }

    pub fn native_id_for(&self, reference: &SafeContentRef) -> Option<u32> {
        self.id_by_target
            .get(&(reference.kind, reference.target.clone()))
            .copied()
            .or_else(|| parse_trailing_number(&reference.target.0))
    }

    pub fn runtime_id(&self, reference: &SafeContentRef) -> Option<String> {
        if reference.kind == SafeContentRefKind::StatusEffect {
            let target = self.status_effect_by_key.get(&reference.target.0)?;
            return Some(qualified_status_effect_id(&StableId(self.campaign_id.clone()), target).0);
        }
        let id = self.native_id_for(reference)?;
        Some(match reference.kind {
            SafeContentRefKind::Battle => format!("classic.battle.{id}"),
            SafeContentRefKind::Item => format!("classic.item.{id}"),
            SafeContentRefKind::Treasure => format!("classic.treasure.{id}"),
            SafeContentRefKind::Shop => format!("classic.shop.{id}"),
            SafeContentRefKind::Spell => format!("classic.spell.{id}"),
            SafeContentRefKind::Monster => format!("classic.monster.{id}"),
            SafeContentRefKind::Quest => format!("quest:{id}"),
            SafeContentRefKind::Message => format!("message:{id}"),
            SafeContentRefKind::Map => reference.target.0.clone(),
            SafeContentRefKind::StatusEffect => unreachable!("handled above"),
        })
    }
}

pub fn slugify_identifier(raw: &str) -> Option<String> {
    let mut out = String::new();
    let mut prev_underscore = false;
    for ch in raw.trim().chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
            prev_underscore = false;
        } else if !prev_underscore && !out.is_empty() {
            out.push('_');
            prev_underscore = true;
        }
    }
    let trimmed = out.trim_matches('_');
    if trimmed.is_empty() || trimmed.as_bytes()[0].is_ascii_digit() {
        return None;
    }
    Some(trimmed.to_string())
}

fn parse_trailing_number(stable_id: &str) -> Option<u32> {
    stable_id
        .rsplit([':', '.'])
        .next()
        .and_then(|segment| segment.parse::<u32>().ok())
}

pub fn closest_match<'a>(needle: &str, haystack: impl Iterator<Item = &'a str>) -> Option<String> {
    let mut best: Option<(usize, &str)> = None;
    let max_distance = (needle.len() / 3).clamp(1, 3);
    for candidate in haystack {
        let distance = edit_distance(needle, candidate);
        if distance <= max_distance && best.is_none_or(|(best_dist, _)| distance < best_dist) {
            best = Some((distance, candidate));
        }
    }
    best.map(|(_, value)| value.to_string())
}

fn edit_distance(left: &str, right: &str) -> usize {
    let right_chars: Vec<char> = right.chars().collect();
    let mut prev: Vec<usize> = (0..=right_chars.len()).collect();
    let mut curr = vec![0; right_chars.len() + 1];
    for (i, left_ch) in left.chars().enumerate() {
        curr[0] = i + 1;
        for (j, right_ch) in right_chars.iter().enumerate() {
            let cost = usize::from(left_ch != *right_ch);
            curr[j + 1] = (prev[j + 1] + 1).min(curr[j] + 1).min(prev[j] + cost);
        }
        std::mem::swap(&mut prev, &mut curr);
    }
    prev[right_chars.len()]
}
