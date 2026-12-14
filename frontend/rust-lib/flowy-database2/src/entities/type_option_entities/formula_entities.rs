use collab_database::fields::formula_type_option::{FormulaCellData, FormulaTypeOption};
use flowy_derive::ProtoBuf;

#[derive(Clone, Debug, Default, PartialEq, Eq, ProtoBuf)]
pub struct FormulaTypeOptionPB {
  #[pb(index = 1)]
  pub expression: String,

  #[pb(index = 2)]
  pub number_format: String,
}

impl From<FormulaTypeOption> for FormulaTypeOptionPB {
  fn from(data: FormulaTypeOption) -> Self {
    Self {
      expression: data.expression,
      number_format: data.number_format,
    }
  }
}

impl From<FormulaTypeOptionPB> for FormulaTypeOption {
  fn from(data: FormulaTypeOptionPB) -> Self {
    Self {
      expression: data.expression,
      number_format: data.number_format,
    }
  }
}

#[derive(Clone, Debug, Default, PartialEq, ProtoBuf)]
pub struct FormulaCellDataPB {
  #[pb(index = 1)]
  pub display: String,

  #[pb(index = 2)]
  pub has_numeric: bool,

  #[pb(index = 3)]
  pub numeric_value: f64,

  #[pb(index = 4)]
  pub error: String,
}

impl From<FormulaCellData> for FormulaCellDataPB {
  fn from(data: FormulaCellData) -> Self {
    Self {
      display: data.display,
      has_numeric: data.numeric.is_some(),
      numeric_value: data.numeric.unwrap_or(0.0),
      error: data.error,
    }
  }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, ProtoBuf)]
pub struct EvaluateFormulaPayloadPB {
  #[pb(index = 1)]
  pub view_id: String,

  #[pb(index = 2)]
  pub expression: String,

  #[pb(index = 3)]
  pub row_id: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, ProtoBuf)]
pub struct FormulaPreviewPB {
  #[pb(index = 1)]
  pub valid: bool,

  #[pb(index = 2)]
  pub result: String,

  #[pb(index = 3)]
  pub error: String,
}
