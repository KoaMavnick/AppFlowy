#[cfg(test)]
mod tests {
  use collab_database::fields::rollup_type_option::{RollupCellData, RollupFunction, RollupTypeOption};
  use std::cmp::Ordering;

  use crate::entities::{TextFilterConditionPB, TextFilterPB};
  use crate::services::field::{TypeOptionCellDataCompare, TypeOptionCellDataFilter};
  use crate::services::field::type_options::rollup_type_option::{
    RollupTargetValue, evaluate_rollup,
  };
  use crate::services::sort::SortCondition;

  #[test]
  fn rollup_aggregations_cover_all_modes() {
    let values = vec![
      RollupTargetValue {
        display: "10".to_string(),
        numeric: Some(10.0),
        timestamp: Some(1700000000),
        is_empty: false,
      },
      RollupTargetValue {
        display: "20".to_string(),
        numeric: Some(20.0),
        timestamp: Some(1700172800), // +2 days
        is_empty: false,
      },
      RollupTargetValue {
        display: "20".to_string(),
        numeric: Some(20.0),
        timestamp: None,
        is_empty: false,
      },
      RollupTargetValue::empty(),
    ];

    assert_eq!(evaluate_rollup(RollupFunction::ShowOriginal, &values).display, "10, 20, 20");
    assert_eq!(evaluate_rollup(RollupFunction::CountAll, &values).numeric, Some(4.0));
    assert_eq!(evaluate_rollup(RollupFunction::CountValues, &values).numeric, Some(3.0));
    assert_eq!(evaluate_rollup(RollupFunction::CountUniqueValues, &values).numeric, Some(2.0));
    assert_eq!(evaluate_rollup(RollupFunction::CountEmpty, &values).numeric, Some(1.0));
    assert_eq!(evaluate_rollup(RollupFunction::CountNotEmpty, &values).numeric, Some(3.0));
    assert_eq!(evaluate_rollup(RollupFunction::PercentEmpty, &values).display, "25%");
    assert_eq!(evaluate_rollup(RollupFunction::PercentNotEmpty, &values).display, "75%");
    assert_eq!(evaluate_rollup(RollupFunction::Sum, &values).numeric, Some(50.0));
    assert_eq!(evaluate_rollup(RollupFunction::Average, &values).display, "16.67");
    assert_eq!(evaluate_rollup(RollupFunction::Median, &values).numeric, Some(20.0));
    assert_eq!(evaluate_rollup(RollupFunction::Min, &values).numeric, Some(10.0));
    assert_eq!(evaluate_rollup(RollupFunction::Max, &values).numeric, Some(20.0));
    assert_eq!(
      evaluate_rollup(RollupFunction::EarliestDate, &values).numeric,
      Some(1700000000.0)
    );
    assert_eq!(
      evaluate_rollup(RollupFunction::LatestDate, &values).numeric,
      Some(1700172800.0)
    );
    assert_eq!(evaluate_rollup(RollupFunction::DateRange, &values).numeric, Some(2.0));
  }

  #[test]
  fn rollup_filter_and_sort_numeric_aware() {
    let ro = RollupTypeOption::default();
    let a = RollupCellData::numeric("9", 9.0);
    let b = RollupCellData::numeric("10", 10.0);
    assert_eq!(ro.apply_cmp(&a, &b, SortCondition::Ascending), Ordering::Less);
    assert!(ro.apply_filter(
      &TextFilterPB {
        condition: TextFilterConditionPB::TextIs,
        content: "10".to_string(),
      },
      &b
    ));
  }
}
