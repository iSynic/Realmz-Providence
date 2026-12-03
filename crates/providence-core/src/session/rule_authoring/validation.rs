use super::*;
use crate::codecs::{decode_caste_rules, decode_race_rules};
use crate::validation::{DraftFieldIssue, FieldSegment};

// Unchanged malformed imported pairs remain evidence; new edits must be coherent.
pub(super) fn validate_changed_ranges(
    draft: &RuleRecordDraft,
    sources: &RuleAuthoringSources<'_>,
    baseline: &RuleAuthoringBaseline<'_>,
) -> Result<(), String> {
    match changed_range_issues(draft, sources, baseline)?
        .into_iter()
        .next()
    {
        Some(issue) => Err(issue.message),
        None => Ok(()),
    }
}

/// Every field-owned problem in a rule draft, keyed by the draft path of the value to fix.
/// Range pairs name their minimum. Problems that belong to no field (a stale family, an
/// occupied destination, a malformed source row) stay with `prepare_rule_draft`.
pub fn rule_draft_field_issues(
    draft: &RuleRecordDraft,
    sources: &RuleAuthoringSources<'_>,
    baseline: &RuleAuthoringBaseline<'_>,
) -> Vec<DraftFieldIssue> {
    let (name, note) = match &draft.edit {
        RuleEdit::Race { definition } => (&definition.name, &definition.description),
        RuleEdit::Caste { definition, .. } => (&definition.name, &definition.description),
    };
    let mut issues = text_issues(name, note);
    issues.extend(changed_range_issues(draft, sources, baseline).unwrap_or_default());
    issues
}

/// Name and note limits, shared by the field check and draft preparation so the
/// author sees one issue per field.
pub(super) fn text_issues(name: &str, note: &str) -> Vec<DraftFieldIssue> {
    let mut issues = Vec::new();
    if name.trim().is_empty() {
        issues.push(DraftFieldIssue::new(
            path(&["definition", "name"], &[]),
            "Enter a name.",
        ));
    } else if name.len() > 1024 {
        issues.push(DraftFieldIssue::new(
            path(&["definition", "name"], &[]),
            "Shorten the name.",
        ));
    }
    if note.len() > 16384 {
        issues.push(DraftFieldIssue::new(
            path(&["definition", "description"], &[]),
            "Shorten the project note.",
        ));
    }
    issues
}

fn changed_range_issues(
    draft: &RuleRecordDraft,
    sources: &RuleAuthoringSources<'_>,
    baseline: &RuleAuthoringBaseline<'_>,
) -> Result<Vec<DraftFieldIssue>, String> {
    let index = usize::from(
        draft
            .copy_source
            .as_ref()
            .map_or(draft.edit.classic_id(), |copy| copy.classic_id)
            - 1,
    );
    let stock_copy = draft
        .copy_source
        .as_ref()
        .is_some_and(|copy| copy.scope == "stock");
    let allocation = draft.allocation && draft.copy_source.is_none();
    let mut issues = Vec::new();
    match &draft.edit {
        RuleEdit::Race { definition } => {
            let source = if stock_copy {
                baseline.race
            } else {
                sources.race
            };
            race_ranges(definition, source, index, allocation, &mut issues)?
        }
        RuleEdit::Caste { definition, .. } => {
            let source = if stock_copy {
                baseline.caste
            } else {
                sources.caste
            };
            caste_ranges(definition, source, index, allocation, &mut issues)?
        }
    }
    Ok(issues)
}

fn race_ranges(
    definition: &crate::model::RaceRuleDefinition,
    source: &[u8],
    index: usize,
    allocation: bool,
    issues: &mut Vec<DraftFieldIssue>,
) -> Result<(), String> {
    let previous = decode_race_rules(source, None).rules;
    let before = &previous
        .get(index)
        .ok_or("The Race source row is missing")?
        .definition;
    let changed = Pairs {
        allocation,
        offset: 0,
    };
    changed.check(
        "Attribute limits",
        path(&["definition", "attributeLimits"], &[]),
        &definition.attribute_limits,
        &before.attribute_limits,
        issues,
    )?;
    for (row, age) in definition.age_ranges.iter().enumerate() {
        changed.check(
            &format!("Age band {}", row + 1),
            path(&["definition", "ageRanges"], &[row]),
            age,
            before.age_ranges.get(row).map(Vec::as_slice).unwrap_or(&[]),
            issues,
        )?;
    }
    Ok(())
}

fn caste_ranges(
    definition: &crate::model::CasteRuleDefinition,
    source: &[u8],
    index: usize,
    allocation: bool,
    issues: &mut Vec<DraftFieldIssue>,
) -> Result<(), String> {
    let previous = decode_caste_rules(source, None).rules;
    let before = &previous
        .get(index)
        .ok_or("The Caste source row is missing")?
        .definition;
    Pairs {
        allocation,
        offset: 0,
    }
    .check(
        "Attribute limits",
        path(&["definition", "attributeLimits"], &[]),
        &definition.attribute_limits,
        &before.attribute_limits,
        issues,
    )?;
    for (row, casting) in definition.spellcaster_rows.iter().enumerate() {
        if casting.len() != 3 {
            return Err("Each casting row requires enabled, start level and maximum level.".into());
        }
        if casting[0] != 0 {
            // The pair starts after the enabled flag, so field indexes are offset by one.
            Pairs {
                allocation,
                offset: 1,
            }
            .check(
                &format!("Casting row {} levels", row + 1),
                path(&["definition", "spellcasterRows"], &[row]),
                &casting[1..],
                before
                    .spellcaster_rows
                    .get(row)
                    .map(|v| &v[1..])
                    .unwrap_or(&[]),
                issues,
            )?;
        }
    }
    Ok(())
}

struct Pairs {
    allocation: bool,
    offset: usize,
}

impl Pairs {
    fn check(
        &self,
        label: &str,
        field: Vec<FieldSegment>,
        values: &[i32],
        before: &[i32],
        issues: &mut Vec<DraftFieldIssue>,
    ) -> Result<(), String> {
        if !values.len().is_multiple_of(2) {
            return Err(format!("{label} requires minimum/maximum pairs."));
        }
        for (index, pair) in values.chunks_exact(2).enumerate() {
            let changed = self.allocation || before.get(index * 2..index * 2 + 2) != Some(pair);
            if changed && pair[0] > pair[1] {
                let mut minimum = field.clone();
                minimum.push(FieldSegment::Index(self.offset + index * 2));
                issues.push(DraftFieldIssue::new(
                    minimum,
                    format!("{label} pair {}: minimum is above maximum.", index + 1),
                ));
            }
        }
        Ok(())
    }
}

fn path(keys: &[&str], indexes: &[usize]) -> Vec<FieldSegment> {
    keys.iter()
        .map(|key| FieldSegment::from(*key))
        .chain(indexes.iter().map(|index| FieldSegment::from(*index)))
        .collect()
}
