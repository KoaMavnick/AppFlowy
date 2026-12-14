#[cfg(test)]
mod tests {
  use collab_database::fields::email_type_option::EmailTypeOption;
  use collab_database::fields::media_type_option::{MediaCellData, MediaFile, MediaTypeOption};
  use collab_database::fields::phone_type_option::PhoneTypeOption;
  use collab_database::fields::relation_type_option::RelationTypeOption;
  use collab_database::fields::select_type_option::SelectOptionIds;
  use collab_database::fields::status_type_option::{StatusGroup, StatusTypeOption};
  use collab_database::fields::TypeOptionCellReader;
  use collab_database::rows::RowId;
  use collab_database::template::relation_parse::RelationCellData;
  use std::cmp::Ordering;

  use crate::entities::{
    MediaFilterConditionPB, MediaFilterPB, RelationFilterConditionPB, RelationFilterPB,
    SelectOptionFilterConditionPB, SelectOptionFilterPB, TextFilterConditionPB, TextFilterPB,
  };
  use crate::services::cell::CellDataChangeset;
  use crate::services::field::{
    SelectOptionCellChangeset, TypeOptionCellDataCompare, TypeOptionCellDataFilter,
  };
  use crate::services::sort::SortCondition;

  #[test]
  fn status_default_groups_filter_and_sort() {
    let status = StatusTypeOption::default();
    assert_eq!(status.select.options.len(), 3);
    assert!(!status.default_option_id.is_empty());

    let todo_id = status.select.options[0].id.clone();
    let in_progress_id = status.select.options[1].id.clone();
    let done_id = status.select.options[2].id.clone();

    assert_eq!(status.group_for_option(&todo_id), StatusGroup::ToDo);
    assert_eq!(
      status.group_for_option(&in_progress_id),
      StatusGroup::InProgress
    );
    assert_eq!(status.group_for_option(&done_id), StatusGroup::Complete);

    let todo_data = SelectOptionIds::from(vec![todo_id.clone()]);
    let done_data = SelectOptionIds::from(vec![done_id.clone()]);
    assert_eq!(
      status.apply_cmp(&todo_data, &done_data, SortCondition::Ascending),
      Ordering::Less
    );
    assert_eq!(
      status.apply_cmp(&todo_data, &done_data, SortCondition::Descending),
      Ordering::Greater
    );

    let filter = SelectOptionFilterPB {
      condition: SelectOptionFilterConditionPB::OptionIs,
      option_ids: vec![in_progress_id.clone()],
    };
    assert!(!status.apply_filter(&filter, &todo_data));
    assert!(status.apply_filter(
      &filter,
      &SelectOptionIds::from(vec![in_progress_id.clone()])
    ));

    let (_cell, applied) = status
      .apply_changeset(
        SelectOptionCellChangeset::from_insert_options(vec![done_id.clone()]),
        None,
      )
      .unwrap();
    assert_eq!(applied.first().map(|s| s.as_str()), Some(done_id.as_str()));
  }

  #[test]
  fn email_and_phone_filter_sort_and_serde() {
    let email = EmailTypeOption;
    let (cell_a, data_a) = email
      .apply_changeset("alice@example.com".to_string(), None)
      .unwrap();
    let (_cell_b, data_b) = email
      .apply_changeset("Bob@example.com".to_string(), None)
      .unwrap();

    assert_eq!(email.stringify_cell(&cell_a), "alice@example.com");
    assert_eq!(
      email.apply_cmp(&data_a, &data_b, SortCondition::Ascending),
      Ordering::Less
    );

    let filter = TextFilterPB {
      condition: TextFilterConditionPB::TextEndsWith,
      content: "@EXAMPLE.COM".to_string(),
    };
    assert!(email.apply_filter(&filter, &data_a));

    let phone = PhoneTypeOption;
    let (pcell, pdata) = phone.apply_changeset("+1-555-0100".to_string(), None).unwrap();
    assert_eq!(phone.stringify_cell(&pcell), "+1-555-0100");
    let pfilter = TextFilterPB {
      condition: TextFilterConditionPB::TextStartsWith,
      content: "+1".to_string(),
    };
    assert!(phone.apply_filter(&pfilter, &pdata));
  }

  #[test]
  fn relation_and_media_filters_and_sorts() {
    let relation = RelationTypeOption::default();
    let empty_rel = RelationCellData::default();
    let populated_rel = RelationCellData {
      row_ids: vec![RowId::from("r1".to_string()), RowId::from("r2".to_string())],
    };

    assert!(relation.apply_filter(
      &RelationFilterPB {
        condition: RelationFilterConditionPB::RelationIsEmpty,
        row_ids: vec![],
      },
      &empty_rel
    ));
    assert!(!relation.apply_filter(
      &RelationFilterPB {
        condition: RelationFilterConditionPB::RelationIsEmpty,
        row_ids: vec![],
      },
      &populated_rel
    ));
    assert!(relation.apply_filter(
      &RelationFilterPB {
        condition: RelationFilterConditionPB::RelationContains,
        row_ids: vec!["r2".to_string()],
      },
      &populated_rel
    ));
    assert_eq!(
      relation.apply_cmp(
        &RelationCellData {
          row_ids: vec![RowId::from("r1".to_string())],
        },
        &populated_rel,
        SortCondition::Ascending
      ),
      Ordering::Less
    );

    let media = MediaTypeOption::default();
    let empty_media = MediaCellData::default();
    let one_media = MediaCellData {
      files: vec![MediaFile {
        id: "m1".to_string(),
        name: "cover.png".to_string(),
        url: "https://example.com/cover.png".to_string(),
        upload_type: Default::default(),
        file_type: Default::default(),
      }],
    };
    assert!(media.apply_filter(
      &MediaFilterPB {
        condition: MediaFilterConditionPB::MediaIsEmpty,
        content: String::new(),
      },
      &empty_media
    ));
    assert!(media.apply_filter(
      &MediaFilterPB {
        condition: MediaFilterConditionPB::MediaIsNotEmpty,
        content: String::new(),
      },
      &one_media
    ));
    assert_eq!(
      media.apply_cmp(&one_media, &empty_media, SortCondition::Ascending),
      Ordering::Less
    );
  }
}
