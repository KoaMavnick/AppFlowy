use collab::util::AnyMapExt;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use serde_repr::{Deserialize_repr, Serialize_repr};

use crate::entity::FieldType;
use crate::fields::{
  TypeOptionCellReader, TypeOptionCellWriter, TypeOptionData, TypeOptionDataBuilder,
};
use crate::rows::{Cell, new_cell_builder};
use crate::template::entity::CELL_DATA;
use crate::template::util::{ToCellString, TypeOptionCellData};

#[derive(
  Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize_repr, Deserialize_repr, Default,
)]
#[repr(u8)]
pub enum RollupFunction {
  #[default]
  ShowOriginal = 0,
  CountAll = 1,
  CountValues = 2,
  CountUniqueValues = 3,
  CountEmpty = 4,
  CountNotEmpty = 5,
  PercentEmpty = 6,
  PercentNotEmpty = 7,
  Sum = 8,
  Average = 9,
  Median = 10,
  Min = 11,
  Max = 12,
  EarliestDate = 13,
  LatestDate = 14,
  DateRange = 15,
}

impl From<u8> for RollupFunction {
  fn from(value: u8) -> Self {
    match value {
      0 => RollupFunction::ShowOriginal,
      1 => RollupFunction::CountAll,
      2 => RollupFunction::CountValues,
      3 => RollupFunction::CountUniqueValues,
      4 => RollupFunction::CountEmpty,
      5 => RollupFunction::CountNotEmpty,
      6 => RollupFunction::PercentEmpty,
      7 => RollupFunction::PercentNotEmpty,
      8 => RollupFunction::Sum,
      9 => RollupFunction::Average,
      10 => RollupFunction::Median,
      11 => RollupFunction::Min,
      12 => RollupFunction::Max,
      13 => RollupFunction::EarliestDate,
      14 => RollupFunction::LatestDate,
      15 => RollupFunction::DateRange,
      _ => RollupFunction::ShowOriginal,
    }
  }
}

impl From<RollupFunction> for u8 {
  fn from(value: RollupFunction) -> Self {
    value as u8
  }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct RollupTypeOption {
  #[serde(default)]
  pub relation_field_id: String,
  #[serde(default)]
  pub target_field_id: String,
  #[serde(default)]
  pub function: RollupFunction,
}

impl From<TypeOptionData> for RollupTypeOption {
  fn from(data: TypeOptionData) -> Self {
    let relation_field_id: String = data.get_as("relation_field_id").unwrap_or_default();
    let target_field_id: String = data.get_as("target_field_id").unwrap_or_default();
    let func_num: i64 = data.get_as("function").unwrap_or(0);
    Self {
      relation_field_id,
      target_field_id,
      function: RollupFunction::from(func_num as u8),
    }
  }
}

impl From<RollupTypeOption> for TypeOptionData {
  fn from(data: RollupTypeOption) -> Self {
    TypeOptionDataBuilder::from([
      ("relation_field_id".into(), data.relation_field_id.into()),
      ("target_field_id".into(), data.target_field_id.into()),
      ("function".into(), ((data.function as u8) as i64).into()),
    ])
  }
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct RollupCellData {
  #[serde(default)]
  pub display: String,
  #[serde(default)]
  pub numeric: Option<f64>,
}

impl RollupCellData {
  pub fn text(display: impl Into<String>) -> Self {
    Self {
      display: display.into(),
      numeric: None,
    }
  }

  pub fn numeric(display: impl Into<String>, value: f64) -> Self {
    Self {
      display: display.into(),
      numeric: Some(value),
    }
  }

  pub fn to_cell(&self) -> Cell {
    let mut cell = new_cell_builder(FieldType::Rollup);
    let encoded = serde_json::to_string(self).unwrap_or_default();
    cell.insert(CELL_DATA.into(), encoded.into());
    cell
  }
}

impl TypeOptionCellData for RollupCellData {
  fn is_cell_empty(&self) -> bool {
    self.display.is_empty() && self.numeric.is_none()
  }
}

impl From<&Cell> for RollupCellData {
  fn from(cell: &Cell) -> Self {
    let raw = cell.get_as::<String>(CELL_DATA).unwrap_or_default();
    if raw.is_empty() {
      return Self::default();
    }
    serde_json::from_str::<RollupCellData>(&raw).unwrap_or_else(|_| Self {
      numeric: raw.parse::<f64>().ok(),
      display: raw,
    })
  }
}

impl From<RollupCellData> for Cell {
  fn from(data: RollupCellData) -> Self {
    data.to_cell()
  }
}

impl ToCellString for RollupCellData {
  fn to_cell_string(&self) -> String {
    self.display.clone()
  }
}

impl TypeOptionCellReader for RollupTypeOption {
  fn json_cell(&self, cell: &Cell) -> Value {
    let data = RollupCellData::from(cell);
    json!(data.display)
  }

  fn numeric_cell(&self, cell: &Cell) -> Option<f64> {
    let data = RollupCellData::from(cell);
    data.numeric.or_else(|| data.display.parse::<f64>().ok())
  }

  fn convert_raw_cell_data(&self, cell_data: &str) -> String {
    serde_json::from_str::<RollupCellData>(cell_data)
      .map(|d| d.display)
      .unwrap_or_else(|_| cell_data.to_string())
  }
}

impl TypeOptionCellWriter for RollupTypeOption {
  fn convert_json_to_cell(&self, json_value: Value) -> Cell {
    let s = match json_value {
      Value::String(s) => s,
      Value::Null => String::new(),
      other => other.to_string(),
    };
    let numeric = s.parse::<f64>().ok();
    RollupCellData {
      display: s,
      numeric,
    }
    .to_cell()
  }
}
