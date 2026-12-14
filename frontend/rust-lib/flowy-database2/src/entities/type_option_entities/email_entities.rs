use collab_database::fields::email_type_option::EmailTypeOption;
use flowy_derive::ProtoBuf;

#[derive(Clone, Debug, Default, ProtoBuf)]
pub struct EmailTypeOptionPB {
  #[pb(index = 1)]
  pub placeholder: String,
}

impl From<EmailTypeOption> for EmailTypeOptionPB {
  fn from(_data: EmailTypeOption) -> Self {
    Self::default()
  }
}

impl From<EmailTypeOptionPB> for EmailTypeOption {
  fn from(_data: EmailTypeOptionPB) -> Self {
    Self
  }
}
