use collab_database::fields::Field;
use collab_database::fields::select_type_option::SelectOptionIds;
use collab_database::rows::Cell;
use collab_database::template::relation_parse::RelationCellData;
use collab_database::template::util::ToCellString;
use flowy_derive::{ProtoBuf, ProtoBuf_Enum};
use flowy_error::ErrorCode;
use std::str::FromStr;

use crate::services::filter::{ParseFilterData, PreFillCellsWithFilter};

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq, ProtoBuf_Enum)]
#[repr(u8)]
pub enum RelationFilterConditionPB {
  #[default]
  RelationIsEmpty = 0,
  RelationIsNotEmpty = 1,
  RelationContains = 2,
  RelationDoesNotContain = 3,
}

impl From<RelationFilterConditionPB> for u32 {
  fn from(value: RelationFilterConditionPB) -> Self {
    value as u32
  }
}

impl TryFrom<u8> for RelationFilterConditionPB {
  type Error = ErrorCode;

  fn try_from(value: u8) -> Result<Self, Self::Error> {
    match value {
      0 => Ok(RelationFilterConditionPB::RelationIsEmpty),
      1 => Ok(RelationFilterConditionPB::RelationIsNotEmpty),
      2 => Ok(RelationFilterConditionPB::RelationContains),
      3 => Ok(RelationFilterConditionPB::RelationDoesNotContain),
      _ => Err(ErrorCode::InvalidParams),
    }
  }
}

#[derive(Eq, PartialEq, ProtoBuf, Debug, Default, Clone)]
pub struct RelationFilterPB {
  #[pb(index = 1)]
  pub condition: RelationFilterConditionPB,

  #[pb(index = 2)]
  pub row_ids: Vec<String>,
}

impl RelationFilterPB {
  pub fn is_visible(&self, cell_data: &RelationCellData) -> bool {
    match self.condition {
      RelationFilterConditionPB::RelationIsEmpty => cell_data.row_ids.is_empty(),
      RelationFilterConditionPB::RelationIsNotEmpty => !cell_data.row_ids.is_empty(),
      RelationFilterConditionPB::RelationContains => {
        if self.row_ids.is_empty() {
          true
        } else {
          self
            .row_ids
            .iter()
            .any(|id| cell_data.row_ids.iter().any(|row_id| row_id.as_str() == id))
        }
      },
      RelationFilterConditionPB::RelationDoesNotContain => {
        if self.row_ids.is_empty() {
          true
        } else {
          self
            .row_ids
            .iter()
            .all(|id| !cell_data.row_ids.iter().any(|row_id| row_id.as_str() == id))
        }
      },
    }
  }
}

impl ParseFilterData for RelationFilterPB {
  fn parse(condition: u8, content: String) -> Self {
    Self {
      condition: RelationFilterConditionPB::try_from(condition)
        .unwrap_or(RelationFilterConditionPB::RelationIsEmpty),
      row_ids: SelectOptionIds::from_str(&content)
        .unwrap_or_default()
        .into_inner(),
    }
  }
}

impl PreFillCellsWithFilter for RelationFilterPB {
  fn get_compliant_cell(&self, _field: &Field) -> Option<Cell> {
    match self.condition {
      RelationFilterConditionPB::RelationContains if !self.row_ids.is_empty() => Some(
        RelationCellData {
          row_ids: self.row_ids.iter().cloned().map(Into::into).collect(),
        }
        .into(),
      ),
      _ => None,
    }
  }
}

impl RelationFilterPB {
  pub fn serialized_row_ids(&self) -> String {
    SelectOptionIds::from(self.row_ids.clone()).to_cell_string()
  }
}
