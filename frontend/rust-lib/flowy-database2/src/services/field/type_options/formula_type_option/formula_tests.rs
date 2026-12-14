#[cfg(test)]
mod tests {
  use std::cmp::Ordering;
  use std::collections::HashMap;

  use collab_database::fields::Field;
  use collab_database::fields::formula_type_option::{FormulaCellData, FormulaTypeOption};
  use collab_database::fields::number_type_option::NumberTypeOption;
  use collab_database::fields::text_type_option::RichTextTypeOption;

  use crate::entities::{FieldType, TextFilterConditionPB, TextFilterPB};
  use crate::services::cell::insert_text_cell;
  use crate::services::field::{
    FormulaValue, RowFormulaContext, StaticFormulaContext, TypeOptionCellDataCompare,
    TypeOptionCellDataFilter, evaluate_formula_to_cell_data,
  };
  use crate::services::sort::SortCondition;

  #[test]
  fn formula_arithmetic_logic_and_strings() {
    let mut values = HashMap::new();
    values.insert("Price".to_string(), FormulaValue::Number(15.0));
    values.insert("Qty".to_string(), FormulaValue::Number(4.0));
    values.insert("Tag".to_string(), FormulaValue::Text("Urgent".to_string()));
    values.insert("Done".to_string(), FormulaValue::Bool(false));
    let mut ctx = StaticFormulaContext::new(values);

    assert_eq!(
      evaluate_formula_to_cell_data("prop(\"Price\") * prop(\"Qty\") + 10", &mut ctx).numeric,
      Some(70.0)
    );
    assert_eq!(
      evaluate_formula_to_cell_data("if(prop(\"Done\"), \"Complete\", upper(prop(\"Tag\")))", &mut ctx).display,
      "URGENT"
    );
    assert_eq!(
      evaluate_formula_to_cell_data("round(10 / 3, 2)", &mut ctx).display,
      "3.33"
    );
    assert_eq!(
      evaluate_formula_to_cell_data("concat(\"Items: \", prop(\"Qty\"), \" (\", length(prop(\"Tag\")), \")\")", &mut ctx).display,
      "Items: 4 (6)"
    );
    assert_eq!(
      evaluate_formula_to_cell_data("contains(prop(\"Tag\"), \"urg\") && !empty(prop(\"Price\"))", &mut ctx).display,
      "true"
    );
    assert!(
      !evaluate_formula_to_cell_data("10 / 0", &mut ctx).error.is_empty(),
      "division by zero should produce error"
    );
  }

  #[test]
  fn formula_dates_and_cycle_detection() {
    let mut values = HashMap::new();
    values.insert("Due".to_string(), FormulaValue::Text("2026-01-10".to_string()));
    values.insert("Start".to_string(), FormulaValue::Text("2026-01-01".to_string()));
    let mut ctx = StaticFormulaContext::new(values);

    assert_eq!(
      evaluate_formula_to_cell_data("dateBetween(prop(\"Due\"), prop(\"Start\"), \"days\")", &mut ctx).numeric,
      Some(9.0)
    );
    assert_eq!(
      evaluate_formula_to_cell_data("formatDate(dateAdd(prop(\"Start\"), 14, \"days\"), \"YYYY-MM-DD\")", &mut ctx).display,
      "2026-01-15"
    );

    // RowFormulaContext cycle protection test
    let mut num_field = Field::new("f_num".to_string(), "Amount".to_string(), FieldType::Number.into(), false);
    num_field.type_options.insert(FieldType::Number.to_string(), NumberTypeOption::default().into());

    let mut cycle_a = Field::new("f_a".to_string(), "A".to_string(), FieldType::Formula.into(), false);
    cycle_a.type_options.insert(
      FieldType::Formula.to_string(),
      FormulaTypeOption {
        expression: "prop(\"B\") + 1".to_string(),
        number_format: String::new(),
      }
      .into(),
    );

    let mut cycle_b = Field::new("f_b".to_string(), "B".to_string(), FieldType::Formula.into(), false);
    cycle_b.type_options.insert(
      FieldType::Formula.to_string(),
      FormulaTypeOption {
        expression: "prop(\"A\") + 1".to_string(),
        number_format: String::new(),
      }
      .into(),
    );

    let mut title_field = Field::new("f_title".to_string(), "Title".to_string(), FieldType::RichText.into(), true);
    title_field.type_options.insert(FieldType::RichText.to_string(), RichTextTypeOption.into());

    let fields = vec![title_field.clone(), num_field, cycle_a.clone(), cycle_b];
    let mut cells = HashMap::new();
    cells.insert(title_field.id.clone(), insert_text_cell("Row 1".to_string(), &title_field));

    let mut row_ctx = RowFormulaContext::new(&fields, &cells, 1700000000, 1700000000);
    let err = row_ctx.evaluate_field(&cycle_a).unwrap_err();
    assert!(err.contains("Circular reference"), "unexpected error: {}", err);
  }

  #[test]
  fn formula_filter_and_sort() {
    let opt = FormulaTypeOption::default();
    let c1 = FormulaCellData::numeric("9", 9.0);
    let c2 = FormulaCellData::numeric("45", 45.0);
    assert_eq!(opt.apply_cmp(&c1, &c2, SortCondition::Ascending), Ordering::Less);

    let filter = TextFilterPB {
      condition: TextFilterConditionPB::TextContains,
      content: "45".to_string(),
    };
    assert!(opt.apply_filter(&filter, &c2));
    assert!(!opt.apply_filter(&filter, &c1));
  }
}
