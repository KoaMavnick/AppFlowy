use crate::entity::FieldType;
use crate::fields::text_type_option::{read_plain_text_json_cell, write_plain_text_cell};
use crate::fields::{
  TypeOptionCellReader, TypeOptionCellWriter, TypeOptionData, TypeOptionDataBuilder,
};
use crate::rows::Cell;
use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct PhoneTypeOption;

impl TypeOptionCellReader for PhoneTypeOption {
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

impl TypeOptionCellWriter for PhoneTypeOption {
  fn convert_json_to_cell(&self, json_value: Value) -> Cell {
    write_plain_text_cell(FieldType::Phone, json_value)
  }
}

impl From<TypeOptionData> for PhoneTypeOption {
  fn from(_data: TypeOptionData) -> Self {
    PhoneTypeOption
  }
}

impl From<PhoneTypeOption> for TypeOptionData {
  fn from(_data: PhoneTypeOption) -> Self {
    TypeOptionDataBuilder::new()
  }
}
