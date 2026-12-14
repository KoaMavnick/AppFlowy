use std::cmp::Ordering;

use collab_database::fields::Field;
use collab_database::fields::formula_type_option::{FormulaCellData, FormulaTypeOption};
use collab_database::rows::Cell;
use collab_database::template::util::{ToCellString, TypeOptionCellData};
use flowy_error::FlowyResult;

use crate::entities::{FieldType, FormulaCellDataPB, TextFilterPB};
use crate::services::cell::{CellDataChangeset, CellDataDecoder};
use crate::services::field::{
  CellDataProtobufEncoder, TypeOption, TypeOptionCellDataCompare, TypeOptionCellDataFilter,
  TypeOptionTransform,
};
use crate::services::sort::SortCondition;

impl TypeOption for FormulaTypeOption {
  type CellData = FormulaCellData;
  type CellChangeset = FormulaCellData;
  type CellProtobufType = FormulaCellDataPB;
  type CellFilter = TextFilterPB;
}

impl TypeOptionTransform for FormulaTypeOption {}

impl CellDataProtobufEncoder for FormulaTypeOption {
  fn protobuf_encode(
    &self,
    cell_data: <Self as TypeOption>::CellData,
  ) -> <Self as TypeOption>::CellProtobufType {
    cell_data.into()
  }
}

impl CellDataDecoder for FormulaTypeOption {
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

impl CellDataChangeset for FormulaTypeOption {
  fn apply_changeset(
    &self,
    changeset: <Self as TypeOption>::CellChangeset,
    _cell: Option<Cell>,
  ) -> FlowyResult<(Cell, <Self as TypeOption>::CellData)> {
    let cell = changeset.to_cell();
    Ok((cell, changeset))
  }
}

impl TypeOptionCellDataFilter for FormulaTypeOption {
  fn apply_filter(
    &self,
    filter: &<Self as TypeOption>::CellFilter,
    cell_data: &<Self as TypeOption>::CellData,
  ) -> bool {
    filter.is_visible(&cell_data.display)
  }
}

impl TypeOptionCellDataCompare for FormulaTypeOption {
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
