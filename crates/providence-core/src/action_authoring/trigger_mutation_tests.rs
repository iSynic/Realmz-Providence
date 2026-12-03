use super::{
    ActionAuthoringInput, ActionFormContext, ActionFormDescribeQuery, ActionTargetKind,
    FormControl, describe_action_form,
};
use crate::model::{ProjectSnapshot, StableId};
use std::collections::BTreeMap;

#[test]
fn single_target_and_land_range_are_independent_named_choices() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-modes".into()));
    let description =
        describe_action_form(&snapshot, &query([0, 21, 100, 13, 18], Default::default())).unwrap();
    assert_eq!(control(&description, "singleTarget").value, 1);
    assert_eq!(control(&description, "actionPointRange").value, 1);
    assert_eq!(control(&description, "activationState").value, 1);
    for key in ["singleTrigger", "rangeStartWithSign", "rangeEnd"] {
        let field = field(&description, key);
        assert_eq!(field.control, FormControl::Target);
        assert_eq!(
            field.target_kind,
            Some(ActionTargetKind::SameMapActionPoint)
        );
    }
}

#[test]
fn named_modes_write_exact_safe_source_values_and_keep_pending_selections() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-write".into()));
    let authoring = ActionAuthoringInput {
        modes: BTreeMap::from([
            ("singleTarget".into(), 0),
            ("actionPointRange".into(), 1),
            ("activationState".into(), 0),
        ]),
        selections: BTreeMap::from([
            ("singleTrigger".into(), 22),
            ("rangeStartWithSign".into(), 13),
            ("rangeEnd".into(), 18),
            ("percent".into(), 75),
        ]),
    };
    let description =
        describe_action_form(&snapshot, &query([0, 21, 100, 0, 0], authoring)).unwrap();
    assert_eq!(description.authoring.resolved_values["singleTrigger"], 0);
    assert_eq!(
        description.authoring.resolved_values["rangeStartWithSign"],
        13
    );
    assert_eq!(description.authoring.resolved_values["rangeEnd"], 18);
    assert_eq!(description.authoring.resolved_values["percent"], -1);
}

#[test]
fn a_dungeon_range_shows_record_numbers_with_pickers_and_keeps_its_signed_words() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-dungeon".into()));
    let description = describe_action_form(
        &snapshot,
        &query([3, 13, -100, -13, -18], Default::default()),
    )
    .unwrap();
    let range = control(&description, "actionPointRange");
    assert_eq!(range.value, 3);
    assert_eq!(range.label, "Action Point Range");
    assert_eq!(control(&description, "singleTarget").value, 1);
    for (key, record) in [("rangeStartWithSign", 13), ("rangeEnd", 18)] {
        let field = field(&description, key);
        assert_eq!(field.control, FormControl::Target);
        assert_eq!(field.value, record);
        assert_eq!(
            field.target_context.level_type,
            Some(crate::model::LevelType::Dungeon)
        );
    }
    assert_eq!(
        description.authoring.resolved_values["rangeStartWithSign"],
        -13
    );
    assert_eq!(description.authoring.resolved_values["rangeEnd"], -18);
    assert_eq!(description.authoring.resolved_values["percent"], -100);
}

#[test]
fn choosing_a_dungeon_range_stores_the_selected_records_negated() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-choose".into()));
    let authoring = ActionAuthoringInput {
        modes: BTreeMap::from([("singleTarget".into(), 0), ("actionPointRange".into(), 3)]),
        selections: BTreeMap::from([("rangeStartWithSign".into(), 39), ("rangeEnd".into(), 47)]),
    };
    let description =
        describe_action_form(&snapshot, &query([3, 0, -100, 4, 6], authoring)).unwrap();
    assert!(description.authoring.errors.is_empty());
    assert_eq!(
        description.authoring.resolved_values["rangeStartWithSign"],
        -39
    );
    assert_eq!(description.authoring.resolved_values["rangeEnd"], -47);
}

#[test]
fn a_range_through_zero_is_preserved_without_a_false_picker() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-import".into()));
    let description =
        describe_action_form(&snapshot, &query([2, 12, -50, -12, 0], Default::default())).unwrap();
    let range = control(&description, "actionPointRange");
    assert_eq!(range.value, 2);
    assert!(range.display.starts_with("Changes dungeon Action Point 0."));
    for key in ["rangeStartWithSign", "rangeEnd"] {
        let field = field(&description, key);
        assert_eq!(field.control, FormControl::Integer);
        assert_eq!(field.target_kind, None);
    }
    assert_eq!(
        description.authoring.resolved_values["rangeStartWithSign"],
        -12
    );
}

#[test]
fn explicit_authoring_rejects_out_of_table_targets_and_chance() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-errors".into()));
    let authoring = ActionAuthoringInput {
        modes: BTreeMap::from([
            ("singleTarget".into(), 1),
            ("actionPointRange".into(), 1),
            ("activationState".into(), 1),
        ]),
        selections: BTreeMap::from([
            ("singleTrigger".into(), 0),
            ("rangeStartWithSign".into(), 20),
            ("rangeEnd".into(), 10),
            ("percent".into(), 101),
        ]),
    };
    let description = describe_action_form(&snapshot, &query([0; 5], authoring)).unwrap();
    assert_eq!(description.authoring.errors.len(), 3);
}

#[test]
fn an_all_zero_step_names_action_point_zero_and_a_range_keeps_zero_as_none() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-zero".into()));
    let description =
        describe_action_form(&snapshot, &query([2, 0, 50, 0, 0], Default::default())).unwrap();
    assert_eq!(control(&description, "singleTarget").value, 1);
    assert_eq!(control(&description, "actionPointRange").value, 0);
    let single = field(&description, "singleTrigger");
    assert_eq!(single.minimum, 0);
    assert_eq!(
        single.target_kind,
        Some(ActionTargetKind::SameMapActionPoint)
    );
    let ranged =
        describe_action_form(&snapshot, &query([2, 0, 50, 4, 6], Default::default())).unwrap();
    assert_eq!(control(&ranged, "singleTarget").value, 0);
    assert_eq!(field(&ranged, "singleTrigger").minimum, 1);
}

#[test]
fn choosing_neither_a_single_target_nor_a_range_is_rejected() {
    let snapshot = ProjectSnapshot::new_authored(StableId("trigger-mutation-neither".into()));
    let authoring = ActionAuthoringInput {
        modes: BTreeMap::from([("singleTarget".into(), 0), ("actionPointRange".into(), 0)]),
        selections: BTreeMap::new(),
    };
    let description =
        describe_action_form(&snapshot, &query([0, 5, 100, 0, 0], authoring)).unwrap();
    assert!(
        description
            .authoring
            .errors
            .iter()
            .any(|error| error.contains("changes Action Point 0"))
    );
}

#[test]
fn rebuilt_target_sets_match_the_runtime_examples() {
    use super::trigger_mutation_targets::changed_records;
    assert_eq!(changed_records([1, 0, 50, 0, 0]), [0]);
    assert_eq!(changed_records([1, 0, 50, 4, 6]), [4, 5, 6]);
    assert_eq!(
        changed_records([3, 39, -100, -39, -47]),
        (39..=47).collect::<Vec<_>>()
    );
    assert_eq!(changed_records([2, 12, -50, -12, 0]), [12, 0]);
    assert_eq!(changed_records([1, 0, -1, -1, -1]), [1]);
    assert_eq!(changed_records([1, 47, 18, -194, 0]), [47, 0]);
    assert!(changed_records([1, 0, 5, -47, -39]).is_empty());
    assert_eq!(changed_records([1, 0, 5, 5, -7]), [5, 6, 7]);
}

fn control<'a>(
    description: &'a super::ActionFormDescription,
    key: &str,
) -> &'a super::AuthoringModeControl {
    description
        .authoring
        .controls
        .iter()
        .find(|control| control.key == key)
        .unwrap()
}

fn field<'a>(
    description: &'a super::ActionFormDescription,
    key: &str,
) -> &'a super::DescribedActionField {
    description
        .fields
        .iter()
        .find(|field| field.key == key)
        .unwrap()
}

fn query(words: [i16; 5], authoring: ActionAuthoringInput) -> ActionFormDescribeQuery {
    ActionFormDescribeQuery {
        action_identity: "realmz.action.13".into(),
        target_native_id: 0,
        values: BTreeMap::from([
            ("level".into(), words[0]),
            ("singleTrigger".into(), words[1]),
            ("percent".into(), words[2]),
            ("rangeStartWithSign".into(), words[3]),
            ("rangeEnd".into(), words[4]),
        ]),
        secondary_values: BTreeMap::new(),
        context: ActionFormContext {
            authoring,
            ..Default::default()
        },
    }
}
