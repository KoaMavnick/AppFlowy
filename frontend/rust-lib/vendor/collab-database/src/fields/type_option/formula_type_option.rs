use collab::util::AnyMapExt;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::entity::FieldType;
use crate::fields::{
  TypeOptionCellReader, TypeOptionCellWriter, TypeOptionData, TypeOptionDataBuilder,
};
use crate::rows::{Cell, new_cell_builder};
use crate::template::entity::CELL_DATA;
use crate::template::util::{ToCellString, TypeOptionCellData};

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct FormulaTypeOption {
  #[serde(default)]
  pub expression: String,
  #[serde(default)]
  pub number_format: String,
}

impl From<TypeOptionData> for FormulaTypeOption {
  fn from(data: TypeOptionData) -> Self {
    let expression: String = data.get_as("expression").unwrap_or_default();
    let number_format: String = data.get_as("number_format").unwrap_or_default();
    Self {
      expression,
      number_format,
    }
  }
}

impl From<FormulaTypeOption> for TypeOptionData {
  fn from(data: FormulaTypeOption) -> Self {
    TypeOptionDataBuilder::from([
      ("expression".into(), data.expression.into()),
      ("number_format".into(), data.number_format.into()),
    ])
  }
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct FormulaCellData {
  #[serde(default)]
  pub display: String,
  #[serde(default)]
  pub numeric: Option<f64>,
  #[serde(default)]
  pub error: String,
}

impl FormulaCellData {
  pub fn text(display: impl Into<String>) -> Self {
    Self {
      display: display.into(),
      numeric: None,
      error: String::new(),
    }
  }

  pub fn numeric(display: impl Into<String>, value: f64) -> Self {
    Self {
      display: display.into(),
      numeric: Some(value),
      error: String::new(),
    }
  }

  pub fn error(err: impl Into<String>) -> Self {
    let err = err.into();
    Self {
      display: format!("Err: {}", err),
      numeric: None,
      error: err,
    }
  }

  pub fn to_cell(&self) -> Cell {
    let mut cell = new_cell_builder(FieldType::Formula);
    let encoded = serde_json::to_string(self).unwrap_or_default();
    cell.insert(CELL_DATA.into(), encoded.into());
    cell
  }
}

impl TypeOptionCellData for FormulaCellData {
  fn is_cell_empty(&self) -> bool {
    self.display.is_empty() && self.numeric.is_none() && self.error.is_empty()
  }
}

impl From<&Cell> for FormulaCellData {
  fn from(cell: &Cell) -> Self {
    let raw = cell.get_as::<String>(CELL_DATA).unwrap_or_default();
    if raw.is_empty() {
      return Self::default();
    }
    serde_json::from_str::<FormulaCellData>(&raw).unwrap_or_else(|_| Self {
      numeric: raw.parse::<f64>().ok(),
      display: raw,
      error: String::new(),
    })
  }
}

impl From<FormulaCellData> for Cell {
  fn from(data: FormulaCellData) -> Self {
    data.to_cell()
  }
}

impl ToCellString for FormulaCellData {
  fn to_cell_string(&self) -> String {
    self.display.clone()
  }
}

impl TypeOptionCellReader for FormulaTypeOption {
  fn json_cell(&self, cell: &Cell) -> Value {
    let data = FormulaCellData::from(cell);
    json!(data.display)
  }

  fn numeric_cell(&self, cell: &Cell) -> Option<f64> {
    let data = FormulaCellData::from(cell);
    data.numeric.or_else(|| data.display.parse::<f64>().ok())
  }

  fn convert_raw_cell_data(&self, cell_data: &str) -> String {
    serde_json::from_str::<FormulaCellData>(cell_data)
      .map(|d| d.display)
      .unwrap_or_else(|_| cell_data.to_string())
  }
}

impl TypeOptionCellWriter for FormulaTypeOption {
  fn convert_json_to_cell(&self, json_value: Value) -> Cell {
    let s = match json_value {
      Value::String(s) => s,
      Value::Null => String::new(),
      other => other.to_string(),
    };
    let numeric = s.parse::<f64>().ok();
    FormulaCellData {
      display: s,
      numeric,
      error: String::new(),
    }
    .to_cell()
  }
}
