//! Authoring hints for Change Action Point State ranges. A range runs by record
//! number (FD-SCENARIO-030), so encodings that were silent no-ops in older Realmz
//! versions now change Action Points. These hints never rewrite authored words.
use crate::action_authoring::trigger_mutation_targets::{describe_records, range_records};
use crate::references::FieldPath;
use crate::validation::{Diagnostic, Severity};

use super::Caller;

pub(super) fn findings(caller: &Caller, words: [i16; 5]) -> Option<Diagnostic> {
    let [_, _, _, start, end] = words;
    let (code, severity, message) = if start < 0 && end >= 0 {
        (
            "range-through-zero",
            Severity::Warning,
            format!(
                "This range runs through zero, so it also changes {}. To end a dungeon range, write its end as a negative number too.",
                describe_records(&range_records(start, end), true)
            ),
        )
    } else if start != 0 && start.unsigned_abs() > end.unsigned_abs() {
        (
            "range-descending",
            Severity::Warning,
            format!(
                "This range runs down from Action Point {} to {}, so it changes no Action Points. Write the lower Action Point first.",
                start.unsigned_abs(),
                end.unsigned_abs()
            ),
        )
    } else if start > 0 && end < 0 {
        (
            "range-end-negative",
            Severity::Information,
            format!(
                "The range end is negative. This changes {}; older Realmz versions changed none of them.",
                describe_records(&range_records(start, end), false)
            ),
        )
    } else {
        return None;
    };
    Some(Diagnostic {
        code: format!("action-settings.code-13.{code}"),
        severity,
        message,
        entity: Some(caller.source.clone()),
        field: Some(FieldPath(format!("actions[{}].extraCode", caller.slot))),
    })
}
