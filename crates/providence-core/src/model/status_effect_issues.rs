//! Per-effect Status Effect rules, keyed by the record field to fix. This is the
//! single statement of those limits: the editor's live draft check, the upsert
//! command and the Rebuilt typecheck all read it. Rules that need the whole
//! project (identity collisions, granted spell existence, hook eligibility) stay
//! with the typecheck.

use super::{
    MAX_FORM_ATTACK_OVERRIDES, MAX_FORM_LOCKED_SLOTS, MAX_FORM_STAT_OVERRIDES,
    MAX_STATUS_EFFECT_MODIFIERS, MAX_STATUS_EFFECT_TAGS, STATUS_EFFECT_LOCKED_SLOTS,
    STATUS_EFFECT_SPELL_SCHOOLS, STATUS_EFFECT_TRAITS, StableId, StatusEffectAttackOverride,
    StatusEffectFormOverlay, StatusEffectKind, StatusEffectRecord, qualified_status_effect_id,
};
use crate::validation::{DraftFieldIssue, FieldSegment};
use std::collections::{BTreeMap, BTreeSet};

struct Issues(Vec<DraftFieldIssue>);

impl Issues {
    fn push(&mut self, field: &[FieldSegment], message: impl Into<String>) {
        self.0
            .push(DraftFieldIssue::new(field.to_vec(), message.into()));
    }
}

fn path(steps: &[&str]) -> Vec<FieldSegment> {
    steps.iter().map(|step| FieldSegment::from(*step)).collect()
}

impl StatusEffectRecord {
    /// Every per-effect problem, keyed by the field path of the value to fix.
    /// `campaign_id` qualifies the ID for its Rebuilt length limit.
    pub fn field_issues(&self, campaign_id: &StableId) -> Vec<DraftFieldIssue> {
        let mut issues = Issues(Vec::new());
        let qualified = qualified_status_effect_id(campaign_id, &self.id);
        if self.id.0.trim().is_empty() || self.id.0.starts_with("realmz.") {
            issues.push(
                &path(&["id"]),
                "Enter an ID that does not start with \"realmz.\".",
            );
        } else if qualified.0.len() > 255 {
            issues.push(
                &path(&["id"]),
                "Shorten the ID; with the scenario prefix it must stay within 255 characters.",
            );
        }
        if self.name.trim().is_empty() || self.name.len() > 128 {
            issues.push(&path(&["name"]), "Enter a name of 1 to 128 characters.");
        }
        if self.description.len() > 1024 {
            issues.push(
                &path(&["description"]),
                "Keep the description within 1,024 characters.",
            );
        }
        if self.icon_resource.len() > 255 {
            issues.push(
                &path(&["iconResource"]),
                "Choose an icon with a shorter resource name.",
            );
        }
        if self.default_duration > 32_767 {
            issues.push(&path(&["defaultDuration"]), "Duration must be 0 to 32767.");
        }
        if !(1..=64).contains(&self.max_stacks) {
            issues.push(&path(&["maxStacks"]), "Max stacks must be 1 to 64.");
        }
        self.tag_issues(&mut issues);
        let mut seen = BTreeSet::new();
        if let Some(bad) = self.implies_conditions.iter().find(|slug| {
            !STATUS_EFFECT_TRAITS.contains(&slug.as_str()) || !seen.insert(slug.as_str())
        }) {
            issues.push(
                &path(&["impliesConditions"]),
                format!("Trait \"{bad}\" is unknown or repeated."),
            );
        }
        self.modifier_issues(&mut issues);
        if let Some(overlay) = &self.form_overlay {
            if self.kind != StatusEffectKind::Form {
                issues.push(
                    &path(&["formOverlay"]),
                    "Only Form effects can change appearance and rules.",
                );
            }
            overlay_issues(overlay, &mut issues);
        }
        issues.0
    }

    fn tag_issues(&self, issues: &mut Issues) {
        let mut seen = BTreeSet::new();
        let bad = self.tags.iter().find(|tag| {
            tag.is_empty() || tag.len() > 64 || tag.to_lowercase() != **tag || !seen.insert(*tag)
        });
        if self.tags.len() > MAX_STATUS_EFFECT_TAGS {
            issues.push(
                &path(&["tags"]),
                format!("Use at most {MAX_STATUS_EFFECT_TAGS} tags."),
            );
        } else if let Some(tag) = bad {
            issues.push(
                &path(&["tags"]),
                format!("Tag \"{tag}\" must be unique, lowercase and 1 to 64 characters."),
            );
        }
    }

    fn modifier_issues(&self, issues: &mut Issues) {
        if self.modifiers.len() > MAX_STATUS_EFFECT_MODIFIERS {
            issues.push(
                &path(&["modifiers"]),
                format!("Use at most {MAX_STATUS_EFFECT_MODIFIERS} stat modifiers."),
            );
        }
        for (index, modifier) in self.modifiers.iter().enumerate() {
            let field = |leaf: &str| vec!["modifiers".into(), index.into(), leaf.into()];
            if modifier.stat.is_empty() || modifier.stat.len() > 64 {
                issues.push(&field("stat"), "Choose a stat for this modifier.");
            } else if !(-32_768..=32_767).contains(&modifier.value) {
                issues.push(
                    &field("value"),
                    format!("{} must be -32768 to 32767.", modifier.stat),
                );
            }
        }
    }
}

fn overlay_issues(overlay: &StatusEffectFormOverlay, issues: &mut Issues) {
    let mut seen = BTreeSet::new();
    if overlay.locked_slots.len() > MAX_FORM_LOCKED_SLOTS {
        issues.push(
            &path(&["formOverlay", "lockedSlots"]),
            format!("Lock at most {MAX_FORM_LOCKED_SLOTS} equipment slots."),
        );
    } else if let Some(slot) = overlay.locked_slots.iter().find(|slot| {
        !STATUS_EFFECT_LOCKED_SLOTS.contains(&slot.as_str()) || !seen.insert(slot.as_str())
    }) {
        issues.push(
            &path(&["formOverlay", "lockedSlots"]),
            format!("Equipment slot \"{slot}\" is unknown or repeated."),
        );
    }
    override_issues("statOverrides", "Stat", &overlay.stat_overrides, issues);
    override_issues("saveOverrides", "Save", &overlay.save_overrides, issues);
    if overlay.attack_overrides.len() > MAX_FORM_ATTACK_OVERRIDES {
        issues.push(
            &path(&["formOverlay", "attackOverrides"]),
            format!("Use at most {MAX_FORM_ATTACK_OVERRIDES} natural attacks."),
        );
    }
    for (index, attack) in overlay.attack_overrides.iter().enumerate() {
        if let Some((leaf, message)) = attack_issue(attack) {
            issues.push(
                &[
                    "formOverlay".into(),
                    "attackOverrides".into(),
                    index.into(),
                    leaf.into(),
                ],
                message,
            );
        }
    }
    if let Some(school) = overlay
        .suppressed_spell_schools
        .iter()
        .find(|school| !STATUS_EFFECT_SPELL_SCHOOLS.contains(&school.as_str()))
    {
        issues.push(
            &path(&["formOverlay", "suppressedSpellSchools"]),
            format!("Spell school \"{school}\" is unknown."),
        );
    }
}

fn override_issues(key: &str, label: &str, values: &BTreeMap<String, i32>, issues: &mut Issues) {
    let field = path(&["formOverlay", key]);
    if values.len() > MAX_FORM_STAT_OVERRIDES {
        issues.push(
            &field,
            format!(
                "Use at most {MAX_FORM_STAT_OVERRIDES} {} overrides.",
                label.to_lowercase()
            ),
        );
    } else if let Some((name, _)) = values.iter().find(|(name, value)| {
        name.is_empty() || name.len() > 64 || !(-32_768..=32_767).contains(*value)
    }) {
        issues.push(
            &field,
            format!("{label} override \"{name}\" must be -32768 to 32767."),
        );
    }
}

fn attack_issue(attack: &StatusEffectAttackOverride) -> Option<(&'static str, String)> {
    let name = attack.name.trim();
    if name.is_empty() {
        return Some(("name", "Name this attack.".into()));
    }
    if attack.damage_type.trim().is_empty() {
        return Some(("damageType", format!("{name}: enter a damage type.")));
    }
    if attack.attacks > 32 {
        return Some((
            "attacks",
            format!("{name}: attacks per round must be 0 to 32."),
        ));
    }
    if !(1..=64).contains(&attack.dice_count) {
        return Some(("diceCount", format!("{name}: dice must be 1 to 64.")));
    }
    if !(1..=1000).contains(&attack.dice_sides) {
        return Some(("diceSides", format!("{name}: die sides must be 1 to 1000.")));
    }
    if !(1..=90).contains(&attack.range) {
        return Some(("range", format!("{name}: range must be 1 to 90 tiles.")));
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn fields(record: &StatusEffectRecord) -> Vec<serde_json::Value> {
        record
            .field_issues(&StableId("campaign".into()))
            .iter()
            .map(|issue| serde_json::to_value(&issue.field).unwrap())
            .collect()
    }

    #[test]
    fn field_issues_key_every_per_effect_rule_to_its_field() {
        let mut record: StatusEffectRecord = serde_json::from_value(json!({
            "id": "bear", "name": "Bear", "kind": "form",
            "formOverlay": {"attackOverrides": [
                {"name": "Claw", "attacks": 1, "diceCount": 1, "diceSides": 6}
            ]}
        }))
        .unwrap();
        assert!(fields(&record).is_empty());
        record.icon_resource = "x".repeat(256);
        record.id = StableId("y".repeat(250));
        record.form_overlay.as_mut().unwrap().attack_overrides[0].dice_sides = 0;
        record.implies_conditions = vec!["not-a-trait".into()];
        assert_eq!(
            fields(&record),
            vec![
                json!(["id"]),
                json!(["iconResource"]),
                json!(["impliesConditions"]),
                json!(["formOverlay", "attackOverrides", 0, "diceSides"]),
            ]
        );
    }
}
