use std::collections::HashSet;

use chrono::DateTime;
use collab_database::fields::Field;
use collab_database::fields::date_type_option::DateCellData;
use collab_database::fields::rollup_type_option::{RollupCellData, RollupFunction};
use collab_database::rows::Cell;
use collab_database::template::timestamp_parse::TimestampCellData;

use crate::entities::{CheckboxCellDataPB, FieldType};
use crate::services::cell::stringify_cell;

#[derive(Debug, Clone, Default)]
pub struct RollupTargetValue {
  pub display: String,
  pub numeric: Option<f64>,
  pub timestamp: Option<i64>,
  pub is_empty: bool,
}

pub fn rollup_target_value_from_cell(field: &Field, cell: Option<&Cell>) -> RollupTargetValue {
  let Some(cell) = cell else {
    return RollupTargetValue::empty();
  };

  let field_type = FieldType::from(field.field_type);
  let display = stringify_cell(cell, field);
  let numeric = match field_type {
    FieldType::Number => display.trim().parse::<f64>().ok(),
    FieldType::Checkbox => {
      let checked = CheckboxCellDataPB::from(cell).is_checked;
      Some(if checked { 1.0 } else { 0.0 })
    },
    FieldType::Rollup => RollupCellData::from(cell).numeric,
    FieldType::Time => display.trim().parse::<f64>().ok(),
    _ => None,
  };
  let timestamp = match field_type {
    FieldType::DateTime => DateCellData::from(cell).timestamp,
    FieldType::CreatedTime | FieldType::LastEditedTime => TimestampCellData::from(cell).timestamp,
    _ => None,
  };

  let is_empty = match field_type {
    FieldType::Checkbox => !CheckboxCellDataPB::from(cell).is_checked,
    _ => display.trim().is_empty() && numeric.is_none() && timestamp.is_none(),
  };

  RollupTargetValue {
    display,
    numeric,
    timestamp,
    is_empty,
  }
}

impl RollupTargetValue {
  pub fn empty() -> Self {
    Self {
      display: String::new(),
      numeric: None,
      timestamp: None,
      is_empty: true,
    }
  }
}

pub fn format_clean_number(value: f64) -> String {
  if !value.is_finite() {
    return "0".to_string();
  }
  if (value.fract()).abs() < 1e-9 {
    format!("{}", value.round() as i64)
  } else {
    let rounded = (value * 100.0).round() / 100.0;
    if (rounded.fract()).abs() < 1e-9 {
      format!("{}", rounded.round() as i64)
    } else {
      format!("{:.2}", rounded)
        .trim_end_matches('0')
        .trim_end_matches('.')
        .to_string()
    }
  }
}

fn format_timestamp_date(ts: i64) -> String {
  DateTime::from_timestamp(ts, 0)
    .map(|dt| dt.format("%Y-%m-%d").to_string())
    .unwrap_or_else(|| ts.to_string())
}

pub fn evaluate_rollup(function: RollupFunction, values: &[RollupTargetValue]) -> RollupCellData {
  match function {
    RollupFunction::ShowOriginal => {
      let parts: Vec<&str> = values
        .iter()
        .filter(|v| !v.is_empty && !v.display.is_empty())
        .map(|v| v.display.as_str())
        .collect();
      RollupCellData::text(parts.join(", "))
    },
    RollupFunction::CountAll => {
      let count = values.len() as f64;
      RollupCellData::numeric(format!("{}", values.len()), count)
    },
    RollupFunction::CountValues | RollupFunction::CountNotEmpty => {
      let count = values.iter().filter(|v| !v.is_empty).count();
      RollupCellData::numeric(format!("{}", count), count as f64)
    },
    RollupFunction::CountUniqueValues => {
      let unique: HashSet<&str> = values
        .iter()
        .filter(|v| !v.is_empty && !v.display.is_empty())
        .map(|v| v.display.as_str())
        .collect();
      RollupCellData::numeric(format!("{}", unique.len()), unique.len() as f64)
    },
    RollupFunction::CountEmpty => {
      let count = values.iter().filter(|v| v.is_empty).count();
      RollupCellData::numeric(format!("{}", count), count as f64)
    },
    RollupFunction::PercentEmpty => {
      if values.is_empty() {
        RollupCellData::numeric("0%", 0.0)
      } else {
        let empty_count = values.iter().filter(|v| v.is_empty).count() as f64;
        let pct = (empty_count / values.len() as f64) * 100.0;
        RollupCellData::numeric(format!("{}%", format_clean_number(pct)), pct)
      }
    },
    RollupFunction::PercentNotEmpty => {
      if values.is_empty() {
        RollupCellData::numeric("0%", 0.0)
      } else {
        let non_empty = values.iter().filter(|v| !v.is_empty).count() as f64;
        let pct = (non_empty / values.len() as f64) * 100.0;
        RollupCellData::numeric(format!("{}%", format_clean_number(pct)), pct)
      }
    },
    RollupFunction::Sum => {
      let nums: Vec<f64> = values.iter().filter_map(|v| v.numeric).collect();
      if nums.is_empty() {
        return RollupCellData::numeric("0", 0.0);
      }
      let sum: f64 = nums.iter().sum();
      RollupCellData::numeric(format_clean_number(sum), sum)
    },
    RollupFunction::Average => {
      let nums: Vec<f64> = values.iter().filter_map(|v| v.numeric).collect();
      if nums.is_empty() {
        return RollupCellData::default();
      }
      let avg = nums.iter().sum::<f64>() / nums.len() as f64;
      RollupCellData::numeric(format_clean_number(avg), avg)
    },
    RollupFunction::Median => {
      let mut nums: Vec<f64> = values.iter().filter_map(|v| v.numeric).collect();
      if nums.is_empty() {
        return RollupCellData::default();
      }
      nums.sort_by(|a, b| a.total_cmp(b));
      let mid = nums.len() / 2;
      let median = if nums.len() % 2 == 1 {
        nums[mid]
      } else {
        (nums[mid - 1] + nums[mid]) / 2.0
      };
      RollupCellData::numeric(format_clean_number(median), median)
    },
    RollupFunction::Min => {
      let min = values
        .iter()
        .filter_map(|v| v.numeric)
        .min_by(|a, b| a.total_cmp(b));
      match min {
        Some(v) => RollupCellData::numeric(format_clean_number(v), v),
        None => RollupCellData::default(),
      }
    },
    RollupFunction::Max => {
      let max = values
        .iter()
        .filter_map(|v| v.numeric)
        .max_by(|a, b| a.total_cmp(b));
      match max {
        Some(v) => RollupCellData::numeric(format_clean_number(v), v),
        None => RollupCellData::default(),
      }
    },
    RollupFunction::EarliestDate => match values.iter().filter_map(|v| v.timestamp).min() {
      Some(ts) => RollupCellData::numeric(format_timestamp_date(ts), ts as f64),
      None => RollupCellData::default(),
    },
    RollupFunction::LatestDate => match values.iter().filter_map(|v| v.timestamp).max() {
      Some(ts) => RollupCellData::numeric(format_timestamp_date(ts), ts as f64),
      None => RollupCellData::default(),
    },
    RollupFunction::DateRange => {
      let times: Vec<i64> = values.iter().filter_map(|v| v.timestamp).collect();
      match (times.iter().min().copied(), times.iter().max().copied()) {
        (Some(min_ts), Some(max_ts)) => {
          let days = ((max_ts - min_ts).abs() as f64 / 86400.0).round();
          RollupCellData::numeric(
            format!(
              "{} -> {} ({}d)",
              format_timestamp_date(min_ts),
              format_timestamp_date(max_ts),
              days as i64
            ),
            days,
          )
        },
        _ => RollupCellData::default(),
      }
    },
  }
}
