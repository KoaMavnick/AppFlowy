use std::cmp::Ordering;

use collab_database::fields::TypeOptionData;
use collab_database::fields::select_type_option::{SelectOption, SelectOptionIds};
use collab_database::fields::status_type_option::{StatusGroup, StatusTypeOption};
use collab_database::rows::Cell;
use flowy_error::FlowyResult;

use crate::entities::{FieldType, SelectOptionCellDataPB, SelectOptionFilterPB};
use crate::services::cell::CellDataChangeset;
use crate::services::field::{
  CellDataProtobufEncoder, SelectOptionCellChangeset, SelectTypeOptionSharedAction, TypeOption,
  TypeOptionCellDataCompare, TypeOptionCellDataFilter, default_order,
};
use crate::services::sort::SortCondition;

impl TypeOption for StatusTypeOption {
  type CellData = SelectOptionIds;
  type CellChangeset = SelectOptionCellChangeset;
  type CellProtobufType = SelectOptionCellDataPB;
  type CellFilter = SelectOptionFilterPB;
}

impl CellDataProtobufEncoder for StatusTypeOption {
  fn protobuf_encode(
    &self,
    cell_data: <Self as TypeOption>::CellData,
  ) -> <Self as TypeOption>::CellProtobufType {
    self.get_selected_options(cell_data).into()
  }
}

impl SelectTypeOptionSharedAction for StatusTypeOption {
  fn number_of_max_options(&self) -> Option<usize> {
    Some(1)
  }

  fn insert_option(&mut self, new_option: SelectOption) {
    let options = self.mut_options();
    if let Some(index) = options
      .iter()
      .position(|option| option.id == new_option.id || option.name == new_option.name)
    {
      options.remove(index);
      options.insert(index, new_option);
    } else {
      options.insert(0, new_option);
    }
    self.ensure_option_groups();
  }

  fn delete_option(&mut self, option_id: &str) {
    let options = self.mut_options();
    if let Some(index) = options.iter().position(|option| option.id == option_id) {
      options.remove(index);
    }
    self.option_groups.remove(option_id);
    if self.default_option_id == option_id {
      self.default_option_id = self
        .select
        .options
        .first()
        .map(|o| o.id.clone())
        .unwrap_or_default();
    }
  }

  fn to_type_option_data(&self) -> TypeOptionData {
    self.clone().into()
  }

  fn options(&self) -> &Vec<SelectOption> {
    &self.select.options
  }

  fn mut_options(&mut self) -> &mut Vec<SelectOption> {
    &mut self.select.options
  }
}

impl CellDataChangeset for StatusTypeOption {
  fn apply_changeset(
    &self,
    changeset: <Self as TypeOption>::CellChangeset,
    cell: Option<Cell>,
  ) -> FlowyResult<(Cell, <Self as TypeOption>::CellData)> {
    let valid_inserted_ids = changeset
      .insert_option_ids
      .into_iter()
      .filter(|id| self.select.options.iter().any(|option| &option.id == id));

    let existing_ids = cell
      .map(|cell| SelectOptionIds::from(&cell))
      .unwrap_or_default()
      .into_inner()
      .into_iter()
      .filter(|id| !changeset.delete_option_ids.contains(id));

    let select_option_ids: SelectOptionIds = valid_inserted_ids
      .chain(existing_ids)
      .take(1)
      .collect::<Vec<_>>()
      .into();

    Ok((
      select_option_ids.to_cell(FieldType::Status),
      select_option_ids,
    ))
  }
}

impl TypeOptionCellDataFilter for StatusTypeOption {
  fn apply_filter(
    &self,
    filter: &<Self as TypeOption>::CellFilter,
    cell_data: &<Self as TypeOption>::CellData,
  ) -> bool {
    let selected_options = self.get_selected_options(cell_data.clone()).select_options;
    filter.is_visible(&selected_options).unwrap_or(true)
  }
}

impl TypeOptionCellDataCompare for StatusTypeOption {
  fn apply_cmp(
    &self,
    cell_data: &<Self as TypeOption>::CellData,
    other_cell_data: &<Self as TypeOption>::CellData,
    sort_condition: SortCondition,
  ) -> Ordering {
    let find_rank = |ids: &SelectOptionIds| -> Option<(StatusGroup, usize)> {
      let id = ids.first()?;
      let idx = self.select.options.iter().position(|opt| &opt.id == id)?;
      Some((self.group_for_option(id), idx))
    };

    match (find_rank(cell_data), find_rank(other_cell_data)) {
      (Some((lg, lidx)), Some((rg, ridx))) => {
        let order = lg.cmp(&rg).then_with(|| lidx.cmp(&ridx));
        sort_condition.evaluate_order(order)
      },
      (Some(_), None) => Ordering::Less,
      (None, Some(_)) => Ordering::Greater,
      (None, None) => default_order(),
    }
  }
}
