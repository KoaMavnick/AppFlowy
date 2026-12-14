use crate::{
  entities::{FieldType, MediaCellChangeset, MediaCellDataPB, MediaFilterConditionPB, MediaFilterPB},
  services::{
    cell::{CellDataChangeset, CellDataDecoder},
    field::{
      CellDataProtobufEncoder, TypeOption, TypeOptionCellData, TypeOptionCellDataCompare,
      TypeOptionCellDataFilter, TypeOptionTransform,
    },
    sort::SortCondition,
  },
};
use collab_database::fields::media_type_option::{MediaCellData, MediaTypeOption};
use collab_database::template::util::ToCellString;
use collab_database::{fields::Field, rows::Cell};
use flowy_error::FlowyResult;
use std::cmp::Ordering;

impl TypeOption for MediaTypeOption {
  type CellData = MediaCellData;
  type CellChangeset = MediaCellChangeset;
  type CellProtobufType = MediaCellDataPB;
  type CellFilter = MediaFilterPB;
}

impl TypeOptionTransform for MediaTypeOption {}

impl CellDataProtobufEncoder for MediaTypeOption {
  fn protobuf_encode(
    &self,
    cell_data: <Self as TypeOption>::CellData,
  ) -> <Self as TypeOption>::CellProtobufType {
    cell_data.into()
  }
}

impl CellDataDecoder for MediaTypeOption {
  fn decode_cell_with_transform(
    &self,
    _cell: &Cell,
    from_field_type: FieldType,
    _field: &Field,
  ) -> Option<<Self as TypeOption>::CellData> {
    match from_field_type {
      FieldType::RichText
      | FieldType::Number
      | FieldType::DateTime
      | FieldType::SingleSelect
      | FieldType::MultiSelect
      | FieldType::Checkbox
      | FieldType::URL
      | FieldType::Summary
      | FieldType::Translate
      | FieldType::Time
      | FieldType::Checklist
      | FieldType::LastEditedTime
      | FieldType::CreatedTime
      | FieldType::Relation
      | FieldType::Status
      | FieldType::Email
      | FieldType::Phone
      | FieldType::Rollup
      | FieldType::Formula
      | FieldType::Media => None,
    }
  }

  fn stringify_cell_data(&self, cell_data: <Self as TypeOption>::CellData) -> String {
    cell_data.to_cell_string()
  }
}

impl CellDataChangeset for MediaTypeOption {
  fn apply_changeset(
    &self,
    changeset: <Self as TypeOption>::CellChangeset,
    cell: Option<Cell>,
  ) -> FlowyResult<(Cell, <Self as TypeOption>::CellData)> {
    if cell.is_none() {
      let cell_data = MediaCellData {
        files: changeset.inserted_files,
      };
      return Ok((cell_data.clone().into(), cell_data));
    }

    let cell_data: MediaCellData = MediaCellData::from(&cell.unwrap());
    let mut files = cell_data.files.clone();
    for removed_id in changeset.removed_ids.iter() {
      if let Some(index) = files.iter().position(|file| file.id == removed_id.clone()) {
        files.remove(index);
      }
    }

    for inserted in changeset.inserted_files.iter() {
      if !files.iter().any(|file| file.id == inserted.id) {
        files.push(inserted.clone())
      }
    }

    let cell_data = MediaCellData { files };

    Ok((Cell::from(cell_data.clone()), cell_data))
  }
}

impl TypeOptionCellDataFilter for MediaTypeOption {
  fn apply_filter(
    &self,
    filter: &<Self as TypeOption>::CellFilter,
    cell_data: &<Self as TypeOption>::CellData,
  ) -> bool {
    match filter.condition {
      MediaFilterConditionPB::MediaIsEmpty => cell_data.files.is_empty(),
      MediaFilterConditionPB::MediaIsNotEmpty => !cell_data.files.is_empty(),
    }
  }
}

impl TypeOptionCellDataCompare for MediaTypeOption {
  fn apply_cmp(
    &self,
    cell_data: &<Self as TypeOption>::CellData,
    other_cell_data: &<Self as TypeOption>::CellData,
    sort_condition: SortCondition,
  ) -> Ordering {
    match (cell_data.files.is_empty(), other_cell_data.is_cell_empty()) {
      (true, true) => Ordering::Equal,
      (true, false) => Ordering::Greater,
      (false, true) => Ordering::Less,
      (false, false) => {
        let left_name = cell_data
          .files
          .first()
          .map(|f| f.name.as_str())
          .unwrap_or_default();
        let right_name = other_cell_data
          .files
          .first()
          .map(|f| f.name.as_str())
          .unwrap_or_default();
        let order = cell_data
          .files
          .len()
          .cmp(&other_cell_data.files.len())
          .then_with(|| left_name.cmp(right_name));
        sort_condition.evaluate_order(order)
      },
    }
  }
}
