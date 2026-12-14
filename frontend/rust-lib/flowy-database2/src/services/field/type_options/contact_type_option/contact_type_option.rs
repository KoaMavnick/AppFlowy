use std::cmp::Ordering;

use collab_database::fields::Field;
use collab_database::fields::email_type_option::EmailTypeOption;
use collab_database::fields::phone_type_option::PhoneTypeOption;
use collab_database::rows::Cell;
use flowy_error::FlowyResult;

use crate::entities::{FieldType, TextFilterPB};
use crate::services::cell::{CellDataChangeset, CellDataDecoder};
use crate::services::field::type_options::text_type_option::{
  apply_string_changeset, compare_string_cells, decode_string_cell_with_transform,
};
use crate::services::field::type_options::util::ProtobufStr;
use crate::services::field::{
  CellDataProtobufEncoder, StringCellData, TypeOption, TypeOptionCellDataCompare,
  TypeOptionCellDataFilter, TypeOptionTransform,
};
use crate::services::sort::SortCondition;

macro_rules! impl_contact_text_type_option {
  ($ty:ty, $field_variant:expr) => {
    impl TypeOption for $ty {
      type CellData = StringCellData;
      type CellChangeset = String;
      type CellProtobufType = ProtobufStr;
      type CellFilter = TextFilterPB;
    }

    impl TypeOptionTransform for $ty {}

    impl CellDataProtobufEncoder for $ty {
      fn protobuf_encode(
        &self,
        cell_data: <Self as TypeOption>::CellData,
      ) -> <Self as TypeOption>::CellProtobufType {
        ProtobufStr::from(cell_data.0)
      }
    }

    impl CellDataDecoder for $ty {
      fn decode_cell_with_transform(
        &self,
        cell: &Cell,
        from_field_type: FieldType,
        field: &Field,
      ) -> Option<<Self as TypeOption>::CellData> {
        decode_string_cell_with_transform(cell, from_field_type, field)
      }

      fn stringify_cell_data(&self, cell_data: <Self as TypeOption>::CellData) -> String {
        cell_data.to_string()
      }
    }

    impl CellDataChangeset for $ty {
      fn apply_changeset(
        &self,
        changeset: <Self as TypeOption>::CellChangeset,
        _cell: Option<Cell>,
      ) -> FlowyResult<(Cell, <Self as TypeOption>::CellData)> {
        apply_string_changeset($field_variant, changeset)
      }
    }

    impl TypeOptionCellDataFilter for $ty {
      fn apply_filter(
        &self,
        filter: &<Self as TypeOption>::CellFilter,
        cell_data: &<Self as TypeOption>::CellData,
      ) -> bool {
        filter.is_visible(cell_data)
      }
    }

    impl TypeOptionCellDataCompare for $ty {
      fn apply_cmp(
        &self,
        cell_data: &<Self as TypeOption>::CellData,
        other_cell_data: &<Self as TypeOption>::CellData,
        sort_condition: SortCondition,
      ) -> Ordering {
        compare_string_cells(cell_data, other_cell_data, sort_condition, true)
      }
    }
  };
}

impl_contact_text_type_option!(EmailTypeOption, FieldType::Email);
impl_contact_text_type_option!(PhoneTypeOption, FieldType::Phone);
