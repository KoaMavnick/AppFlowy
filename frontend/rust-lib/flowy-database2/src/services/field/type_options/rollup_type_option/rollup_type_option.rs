use std::cmp::Ordering;

use collab_database::fields::Field;
use collab_database::fields::rollup_type_option::{RollupCellData, RollupTypeOption};
use collab_database::rows::Cell;
use collab_database::template::util::{ToCellString, TypeOptionCellData};
use flowy_error::FlowyResult;

use crate::entities::{FieldType, RollupCellDataPB, TextFilterPB};
use crate::services::cell::{CellDataChangeset, CellDataDecoder};
use crate::services::field::{
  CellDataProtobufEncoder, TypeOption, TypeOptionCellDataCompare, TypeOptionCellDataFilter,
  TypeOptionTransform,
};
use crate::services::sort::SortCondition;

impl TypeOption for RollupTypeOption {
  type CellData = RollupCellData;
  type CellChangeset = RollupCellData;
  type CellProtobufType = RollupCellDataPB;
  type CellFilter = TextFilterPB;
}

impl TypeOptionTransform for RollupTypeOption {}

impl CellDataProtobufEncoder for RollupTypeOption {
  fn protobuf_encode(
    &self,
    cell_data: <Self as TypeOption>::CellData,
  ) -> <Self as TypeOption>::CellProtobufType {
    cell_data.into()
  }
}

impl CellDataDecoder for RollupTypeOption {
  fn decode_cell_with_transform(
    &self,
    _cell: &Cell,
    _from_field_type: FieldType,
    _field: &Field,
  ) -> Option<<Self as TypeOption>::CellData> {
    None
  }

  fn stringify_cell_data(&self, cell_data: <Self as TypeOption>::CellData) -> String {
    cell_data.to_cell_string()
  }
}

impl CellDataChangeset for RollupTypeOption {
  fn apply_changeset(
    &self,
    changeset: <Self as TypeOption>::CellChangeset,
    _cell: Option<Cell>,
  ) -> FlowyResult<(Cell, <Self as TypeOption>::CellData)> {
    let cell = changeset.to_cell();
    Ok((cell, changeset))
  }
}

impl TypeOptionCellDataFilter for RollupTypeOption {
  fn apply_filter(
    &self,
    filter: &<Self as TypeOption>::CellFilter,
    cell_data: &<Self as TypeOption>::CellData,
  ) -> bool {
    filter.is_visible(&cell_data.display)
  }
}

impl TypeOptionCellDataCompare for RollupTypeOption {
  fn apply_cmp(
    &self,
    cell_data: &<Self as TypeOption>::CellData,
    other_cell_data: &<Self as TypeOption>::CellData,
    sort_condition: SortCondition,
  ) -> Ordering {
    match (cell_data.is_cell_empty(), other_cell_data.is_cell_empty()) {
      (true, true) => Ordering::Equal,
      (true, false) => Ordering::Greater,
      (false, true) => Ordering::Less,
      (false, false) => {
        let order = match (cell_data.numeric, other_cell_data.numeric) {
          (Some(a), Some(b)) => a.total_cmp(&b),
          _ => cell_data
            .display
            .to_lowercase()
            .cmp(&other_cell_data.display.to_lowercase()),
        };
        sort_condition.evaluate_order(order)
      },
    }
  }
}
