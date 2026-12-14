use collab_database::fields::rollup_type_option::{
  RollupCellData, RollupFunction, RollupTypeOption,
};
use flowy_derive::{ProtoBuf, ProtoBuf_Enum};

#[derive(ProtoBuf_Enum, PartialEq, Eq, Debug, Clone, Copy, Default)]
#[repr(u8)]
pub enum RollupFunctionPB {
  #[default]
  RollupShowOriginal = 0,
  RollupCountAll = 1,
  RollupCountValues = 2,
  RollupCountUniqueValues = 3,
  RollupCountEmpty = 4,
  RollupCountNotEmpty = 5,
  RollupPercentEmpty = 6,
  RollupPercentNotEmpty = 7,
  RollupSum = 8,
  RollupAverage = 9,
  RollupMedian = 10,
  RollupMin = 11,
  RollupMax = 12,
  RollupEarliestDate = 13,
  RollupLatestDate = 14,
  RollupDateRange = 15,
}

impl From<RollupFunction> for RollupFunctionPB {
  fn from(func: RollupFunction) -> Self {
    match func {
      RollupFunction::ShowOriginal => RollupFunctionPB::RollupShowOriginal,
      RollupFunction::CountAll => RollupFunctionPB::RollupCountAll,
      RollupFunction::CountValues => RollupFunctionPB::RollupCountValues,
      RollupFunction::CountUniqueValues => RollupFunctionPB::RollupCountUniqueValues,
      RollupFunction::CountEmpty => RollupFunctionPB::RollupCountEmpty,
      RollupFunction::CountNotEmpty => RollupFunctionPB::RollupCountNotEmpty,
      RollupFunction::PercentEmpty => RollupFunctionPB::RollupPercentEmpty,
      RollupFunction::PercentNotEmpty => RollupFunctionPB::RollupPercentNotEmpty,
      RollupFunction::Sum => RollupFunctionPB::RollupSum,
      RollupFunction::Average => RollupFunctionPB::RollupAverage,
      RollupFunction::Median => RollupFunctionPB::RollupMedian,
      RollupFunction::Min => RollupFunctionPB::RollupMin,
      RollupFunction::Max => RollupFunctionPB::RollupMax,
      RollupFunction::EarliestDate => RollupFunctionPB::RollupEarliestDate,
      RollupFunction::LatestDate => RollupFunctionPB::RollupLatestDate,
      RollupFunction::DateRange => RollupFunctionPB::RollupDateRange,
    }
  }
}

impl From<RollupFunctionPB> for RollupFunction {
  fn from(func: RollupFunctionPB) -> Self {
    match func {
      RollupFunctionPB::RollupShowOriginal => RollupFunction::ShowOriginal,
      RollupFunctionPB::RollupCountAll => RollupFunction::CountAll,
      RollupFunctionPB::RollupCountValues => RollupFunction::CountValues,
      RollupFunctionPB::RollupCountUniqueValues => RollupFunction::CountUniqueValues,
      RollupFunctionPB::RollupCountEmpty => RollupFunction::CountEmpty,
      RollupFunctionPB::RollupCountNotEmpty => RollupFunction::CountNotEmpty,
      RollupFunctionPB::RollupPercentEmpty => RollupFunction::PercentEmpty,
      RollupFunctionPB::RollupPercentNotEmpty => RollupFunction::PercentNotEmpty,
      RollupFunctionPB::RollupSum => RollupFunction::Sum,
      RollupFunctionPB::RollupAverage => RollupFunction::Average,
      RollupFunctionPB::RollupMedian => RollupFunction::Median,
      RollupFunctionPB::RollupMin => RollupFunction::Min,
      RollupFunctionPB::RollupMax => RollupFunction::Max,
      RollupFunctionPB::RollupEarliestDate => RollupFunction::EarliestDate,
      RollupFunctionPB::RollupLatestDate => RollupFunction::LatestDate,
      RollupFunctionPB::RollupDateRange => RollupFunction::DateRange,
    }
  }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, ProtoBuf)]
pub struct RollupTypeOptionPB {
  #[pb(index = 1)]
  pub relation_field_id: String,

  #[pb(index = 2)]
  pub target_field_id: String,

  #[pb(index = 3)]
  pub function: RollupFunctionPB,
}

impl From<RollupTypeOption> for RollupTypeOptionPB {
  fn from(data: RollupTypeOption) -> Self {
    Self {
      relation_field_id: data.relation_field_id,
      target_field_id: data.target_field_id,
      function: data.function.into(),
    }
  }
}

impl From<RollupTypeOptionPB> for RollupTypeOption {
  fn from(data: RollupTypeOptionPB) -> Self {
    Self {
      relation_field_id: data.relation_field_id,
      target_field_id: data.target_field_id,
      function: data.function.into(),
    }
  }
}

#[derive(Clone, Debug, Default, PartialEq, ProtoBuf)]
pub struct RollupCellDataPB {
  #[pb(index = 1)]
  pub display: String,

  #[pb(index = 2)]
  pub has_numeric: bool,

  #[pb(index = 3)]
  pub numeric_value: f64,
}

impl From<RollupCellData> for RollupCellDataPB {
  fn from(data: RollupCellData) -> Self {
    Self {
      display: data.display,
      has_numeric: data.numeric.is_some(),
      numeric_value: data.numeric.unwrap_or(0.0),
    }
  }
}
