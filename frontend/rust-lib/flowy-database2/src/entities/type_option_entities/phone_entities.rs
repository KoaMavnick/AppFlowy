use collab_database::fields::phone_type_option::PhoneTypeOption;
use flowy_derive::ProtoBuf;

#[derive(Clone, Debug, Default, ProtoBuf)]
pub struct PhoneTypeOptionPB {
  #[pb(index = 1)]
  pub placeholder: String,
}

impl From<PhoneTypeOption> for PhoneTypeOptionPB {
  fn from(_data: PhoneTypeOption) -> Self {
    Self::default()
  }
}

impl From<PhoneTypeOptionPB> for PhoneTypeOption {
  fn from(_data: PhoneTypeOptionPB) -> Self {
    Self
  }
}
