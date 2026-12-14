use std::collections::HashMap;
use std::ops::{Deref, DerefMut};

use collab::util::AnyMapExt;
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::entity::FieldType;
use crate::fields::select_type_option::{
  SelectOption, SelectOptionColor, SelectTypeOption, cell_from_json_value,
};
use crate::fields::{
  TypeOptionCellReader, TypeOptionCellWriter, TypeOptionData, TypeOptionDataBuilder,
};
use crate::rows::Cell;
use crate::template::entity::CELL_DATA;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize, Default)]
#[repr(u8)]
pub enum StatusGroup {
  #[default]
  ToDo = 0,
  InProgress = 1,
  Complete = 2,
}

impl From<u8> for StatusGroup {
  fn from(value: u8) -> Self {
    match value {
      1 => StatusGroup::InProgress,
      2 => StatusGroup::Complete,
      _ => StatusGroup::ToDo,
    }
  }
}

impl From<StatusGroup> for u8 {
  fn from(group: StatusGroup) -> Self {
    group as u8
  }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StatusTypeOption {
  #[serde(flatten)]
  pub select: SelectTypeOption,
  #[serde(default)]
  pub option_groups: HashMap<String, StatusGroup>,
  #[serde(default)]
  pub default_option_id: String,
}

impl Default for StatusTypeOption {
  fn default() -> Self {
    let not_started = SelectOption::with_color("Not started", SelectOptionColor::Purple);
    let in_progress = SelectOption::with_color("In progress", SelectOptionColor::Blue);
    let done = SelectOption::with_color("Done", SelectOptionColor::Green);
    let default_option_id = not_started.id.clone();

    let mut option_groups = HashMap::new();
    option_groups.insert(not_started.id.clone(), StatusGroup::ToDo);
    option_groups.insert(in_progress.id.clone(), StatusGroup::InProgress);
    option_groups.insert(done.id.clone(), StatusGroup::Complete);

    Self {
      select: SelectTypeOption {
        options: vec![not_started, in_progress, done],
        disable_color: false,
      },
      option_groups,
      default_option_id,
    }
  }
}

impl StatusTypeOption {
  pub fn empty() -> Self {
    Self {
      select: SelectTypeOption::default(),
      option_groups: HashMap::new(),
      default_option_id: String::new(),
    }
  }

  pub fn group_for_option(&self, option_id: &str) -> StatusGroup {
    self
      .option_groups
      .get(option_id)
      .copied()
      .unwrap_or(StatusGroup::ToDo)
  }

  pub fn ensure_option_groups(&mut self) {
    let valid_ids: std::collections::HashSet<String> =
      self.select.options.iter().map(|o| o.id.clone()).collect();
    self.option_groups.retain(|id, _| valid_ids.contains(id));
    for opt in &self.select.options {
      self.option_groups.entry(opt.id.clone()).or_insert_with(|| {
        let lower = opt.name.to_lowercase();
        if lower.contains("done") || lower.contains("complete") || lower.contains("finish") {
          StatusGroup::Complete
        } else if lower.contains("progress") || lower.contains("doing") || lower.contains("review") {
          StatusGroup::InProgress
        } else {
          StatusGroup::ToDo
        }
      });
    }
    if !self.default_option_id.is_empty() && !valid_ids.contains(&self.default_option_id) {
      self.default_option_id = self
        .select
        .options
        .first()
        .map(|o| o.id.clone())
        .unwrap_or_default();
    }
  }
}

impl Deref for StatusTypeOption {
  type Target = SelectTypeOption;

  fn deref(&self) -> &Self::Target {
    &self.select
  }
}

impl DerefMut for StatusTypeOption {
  fn deref_mut(&mut self) -> &mut Self::Target {
    &mut self.select
  }
}

impl TypeOptionCellReader for StatusTypeOption {
  fn json_cell(&self, cell: &Cell) -> Value {
    match cell.get_as::<String>(CELL_DATA) {
      None => Value::Null,
      Some(id) => self
        .select
        .options
        .iter()
        .find(|option| option.id == id)
        .map(|option| option.name.clone())
        .unwrap_or_default()
        .into(),
    }
  }

  fn numeric_cell(&self, cell: &Cell) -> Option<f64> {
    self.select.numeric_cell(cell)
  }

  fn convert_raw_cell_data(&self, text: &str) -> String {
    self.select.convert_raw_cell_data(text)
  }
}

impl TypeOptionCellWriter for StatusTypeOption {
  fn convert_json_to_cell(&self, value: Value) -> Cell {
    cell_from_json_value(value, &self.select.options, FieldType::Status)
  }
}

impl From<TypeOptionData> for StatusTypeOption {
  fn from(data: TypeOptionData) -> Self {
    let mut parsed = data
      .get_as::<String>("content")
      .and_then(|s| serde_json::from_str::<StatusTypeOption>(&s).ok())
      .unwrap_or_else(StatusTypeOption::default);
    parsed.ensure_option_groups();
    parsed
  }
}

impl From<StatusTypeOption> for TypeOptionData {
  fn from(mut data: StatusTypeOption) -> Self {
    data.ensure_option_groups();
    let content = serde_json::to_string(&data).unwrap_or_default();
    TypeOptionDataBuilder::from([("content".into(), content.into())])
  }
}
