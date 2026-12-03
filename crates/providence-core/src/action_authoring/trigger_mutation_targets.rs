//! The Action Point records a Change Action Point State step changes.
//!
//! This follows the corrected rule in Rebuilt's fidelity ledger FD-SCENARIO-029
//! and FD-SCENARIO-030, which Castle `newland.c:1881-1917` lacked. With no range,
//! word 1 zero names Action Point 0 instead of nothing. A range runs over the
//! record numbers `abs(start)..=abs(end)`; the start's sign only selects land or
//! dungeon. The nonnegative records of Castle's signed `start..=end` loop still
//! change, so a range through zero keeps Castle's Action Point 0, and no negative
//! record is ever written. Authored words are never rewritten to match.

/// Changed records in Rebuilt's order: the single target, then the range.
/// Unplaced records stay in the list; the runtime skips them silently.
/// Tests pin it against Rebuilt's examples; production reads only the range.
#[cfg(test)]
pub(crate) fn changed_records(words: [i16; 5]) -> Vec<i32> {
    let [_, single, _, start, end] = words.map(i32::from);
    let mut records = Vec::new();
    if single != 0 || (start == 0 && end == 0) {
        records.push(single);
    }
    for record in range_records(words[3], words[4]) {
        if !records.contains(&record) {
            records.push(record);
        }
    }
    records
}

/// The records the range alone changes, excluding the single target.
pub(crate) fn range_records(start: i16, end: i16) -> Vec<i32> {
    let (start, end) = (i32::from(start), i32::from(end));
    let mut records = Vec::new();
    if start != 0 {
        for record in (start.abs()..=end.abs()).chain(start.max(0)..=end) {
            if !records.contains(&record) {
                records.push(record);
            }
        }
    }
    records
}

/// Author-facing summary, such as "dungeon Action Points 13 through 18".
pub(crate) fn describe_records(records: &[i32], dungeon: bool) -> String {
    let kind = if dungeon { "dungeon" } else { "land" };
    let mut sorted = records.to_vec();
    sorted.sort_unstable();
    let mut runs: Vec<(i32, i32)> = Vec::new();
    for record in sorted {
        match runs.last_mut() {
            Some((_, last)) if *last + 1 == record => *last = record,
            _ => runs.push((record, record)),
        }
    }
    let parts: Vec<String> = runs
        .iter()
        .map(|(first, last)| {
            if first == last {
                first.to_string()
            } else {
                format!("{first} through {last}")
            }
        })
        .collect();
    match parts.as_slice() {
        [] => format!("no {kind} Action Points"),
        [one] if runs[0].0 == runs[0].1 => format!("{kind} Action Point {one}"),
        _ => format!("{kind} Action Points {}", parts.join(", ")),
    }
}
