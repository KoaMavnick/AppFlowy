use crate::entity::FieldType;
use crate::fields::text_type_option::{read_plain_text_json_cell, write_plain_text_cell};
use crate::fields::{
  TypeOptionCellReader, TypeOptionCellWriter, TypeOptionData, TypeOptionDataBuilder,
};
use crate::rows::Cell;
use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct EmailTypeOption;

impl TypeOptionCellReader for EmailTypeOption {
  fn json_cell(&self, cell: &Cell) -> Value {
    read_plain_text_json_cell(self, cell)
  }

  fn numeric_cell(&self, _cell: &Cell) -> Option<f64> {
    None
  }

  fn convert_raw_cell_data(&self, text: &str) -> String {
    text.to_string()
  }
}

impl TypeOptionCellWriter for EmailTypeOption {
  fn convert_json_to_cell(&self, json_value: Value) -> Cell {
    write_plain_text_cell(FieldType::Email, json_value)
  }
}

impl From<TypeOptionData> for EmailTypeOption {
  fn from(_data: TypeOptionData) -> Self {
    EmailTypeOption
  }
}

impl From<EmailTypeOption> for TypeOptionData {
  fn from(_data: EmailTypeOption) -> Self {
    TypeOptionDataBuilder::new()
  }
}
