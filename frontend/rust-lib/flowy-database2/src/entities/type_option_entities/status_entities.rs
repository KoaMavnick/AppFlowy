use std::collections::HashMap;

use collab_database::fields::status_type_option::{StatusGroup, StatusTypeOption};
use flowy_derive::{ProtoBuf, ProtoBuf_Enum};

use crate::entities::SelectOptionPB;

#[derive(ProtoBuf_Enum, PartialEq, Eq, Debug, Clone, Copy, Default)]
#[repr(u8)]
pub enum StatusGroupPB {
  #[default]
  ToDo = 0,
  InProgress = 1,
  Complete = 2,
}

impl From<StatusGroup> for StatusGroupPB {
  fn from(group: StatusGroup) -> Self {
    match group {
      StatusGroup::ToDo => StatusGroupPB::ToDo,
      StatusGroup::InProgress => StatusGroupPB::InProgress,
      StatusGroup::Complete => StatusGroupPB::Complete,
    }
  }
}

impl From<StatusGroupPB> for StatusGroup {
  fn from(group: StatusGroupPB) -> Self {
    match group {
      StatusGroupPB::ToDo => StatusGroup::ToDo,
      StatusGroupPB::InProgress => StatusGroup::InProgress,
      StatusGroupPB::Complete => StatusGroup::Complete,
    }
  }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, ProtoBuf)]
pub struct StatusOptionGroupPB {
  #[pb(index = 1)]
  pub option_id: String,

  #[pb(index = 2)]
  pub group: StatusGroupPB,
}

#[derive(Clone, Debug, Default, ProtoBuf)]
pub struct StatusTypeOptionPB {
  #[pb(index = 1)]
  pub options: Vec<SelectOptionPB>,

  #[pb(index = 2)]
  pub option_groups: Vec<StatusOptionGroupPB>,

  #[pb(index = 3)]
  pub default_option_id: String,

  #[pb(index = 4)]
  pub disable_color: bool,
}

impl From<StatusTypeOption> for StatusTypeOptionPB {
  fn from(data: StatusTypeOption) -> Self {
    let option_groups = data
      .select
      .options
      .iter()
      .map(|opt| StatusOptionGroupPB {
        option_id: opt.id.clone(),
        group: data.group_for_option(&opt.id).into(),
      })
      .collect();

    Self {
      options: data.select.options.into_iter().map(Into::into).collect(),
      option_groups,
      default_option_id: data.default_option_id,
      disable_color: data.select.disable_color,
    }
  }
}

impl From<StatusTypeOptionPB> for StatusTypeOption {
  fn from(data: StatusTypeOptionPB) -> Self {
    let mut option_groups = HashMap::new();
    for entry in data.option_groups {
      option_groups.insert(entry.option_id, entry.group.into());
    }
    let mut parsed = StatusTypeOption {
      select: collab_database::fields::select_type_option::SelectTypeOption {
        options: data.options.into_iter().map(Into::into).collect(),
        disable_color: data.disable_color,
      },
      option_groups,
      default_option_id: data.default_option_id,
    };
    parsed.ensure_option_groups();
    parsed
  }
}
