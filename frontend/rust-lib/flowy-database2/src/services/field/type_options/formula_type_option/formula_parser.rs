use std::collections::{HashMap, HashSet};

use chrono::{DateTime, Datelike, Duration, NaiveDate, Timelike, Utc};
use collab_database::fields::Field;
use collab_database::fields::date_type_option::DateCellData;
use collab_database::fields::formula_type_option::{FormulaCellData, FormulaTypeOption};
use collab_database::fields::rollup_type_option::RollupCellData;
use collab_database::rows::Cell;
use collab_database::template::timestamp_parse::TimestampCellData;

use crate::entities::{CheckboxCellDataPB, FieldType};
use crate::services::cell::stringify_cell;

#[derive(Debug, Clone, PartialEq)]
pub enum FormulaValue {
  Null,
  Number(f64),
  Bool(bool),
  Text(String),
  Date(i64),
}

impl FormulaValue {
  pub fn is_empty(&self) -> bool {
    match self {
      FormulaValue::Null => true,
      FormulaValue::Text(s) => s.trim().is_empty(),
      FormulaValue::Number(n) => !n.is_finite(),
      FormulaValue::Bool(b) => !*b,
      FormulaValue::Date(_) => false,
    }
  }

  pub fn as_bool(&self) -> bool {
    match self {
      FormulaValue::Null => false,
      FormulaValue::Bool(b) => *b,
      FormulaValue::Number(n) => n.is_finite() && n.abs() > 1e-12,
      FormulaValue::Text(s) => !s.is_empty() && !s.eq_ignore_ascii_case("false"),
      FormulaValue::Date(_) => true,
    }
  }

  pub fn as_number(&self) -> Result<f64, String> {
    match self {
      FormulaValue::Null => Ok(0.0),
      FormulaValue::Number(n) => Ok(*n),
      FormulaValue::Bool(b) => Ok(if *b { 1.0 } else { 0.0 }),
      FormulaValue::Date(ts) => Ok(*ts as f64),
      FormulaValue::Text(s) => {
        let trimmed = s.trim();
        if trimmed.is_empty() {
          Ok(0.0)
        } else {
          trimmed
            .parse::<f64>()
            .map_err(|_| format!("Cannot convert '{}' to number", trimmed))
        }
      },
    }
  }

  pub fn as_text(&self) -> String {
    match self {
      FormulaValue::Null => String::new(),
      FormulaValue::Number(n) => format_formula_number(*n),
      FormulaValue::Bool(b) => if *b { "true" } else { "false" }.to_string(),
      FormulaValue::Text(s) => s.clone(),
      FormulaValue::Date(ts) => format_timestamp(*ts, None),
    }
  }

  pub fn as_timestamp(&self) -> Result<i64, String> {
    match self {
      FormulaValue::Date(ts) => Ok(*ts),
      FormulaValue::Number(n) => Ok(*n as i64),
      FormulaValue::Text(s) => parse_date_string(s)
        .ok_or_else(|| format!("Cannot parse '{}' as date", s)),
      _ => Err("Expected date value".to_string()),
    }
  }

  pub fn to_cell_data(&self) -> FormulaCellData {
    match self {
      FormulaValue::Null => FormulaCellData::default(),
      FormulaValue::Number(n) => FormulaCellData::numeric(format_formula_number(*n), *n),
      FormulaValue::Bool(b) => {
        FormulaCellData::numeric(if *b { "true" } else { "false" }, if *b { 1.0 } else { 0.0 })
      },
      FormulaValue::Text(s) => FormulaCellData::text(s.clone()),
      FormulaValue::Date(ts) => {
        FormulaCellData::numeric(format_timestamp(*ts, None), *ts as f64)
      },
    }
  }
}

pub fn format_formula_number(value: f64) -> String {
  if !value.is_finite() {
    return "0".to_string();
  }
  if (value.fract()).abs() < 1e-9 {
    format!("{}", value.round() as i64)
  } else {
    let rounded = (value * 10000.0).round() / 10000.0;
    if (rounded.fract()).abs() < 1e-9 {
      format!("{}", rounded.round() as i64)
    } else {
      format!("{:.4}", rounded)
        .trim_end_matches('0')
        .trim_end_matches('.')
        .to_string()
    }
  }
}

fn format_timestamp(ts: i64, fmt: Option<&str>) -> String {
  let Some(dt) = DateTime::from_timestamp(ts, 0) else {
    return ts.to_string();
  };
  if let Some(custom) = fmt {
    let chrono_fmt = custom
      .replace("YYYY", "%Y")
      .replace("YY", "%y")
      .replace("MM", "%m")
      .replace("DD", "%d")
      .replace("HH", "%H")
      .replace("mm", "%M")
      .replace("ss", "%S");
    return dt.format(&chrono_fmt).to_string();
  }
  if dt.hour() == 0 && dt.minute() == 0 && dt.second() == 0 {
    dt.format("%Y-%m-%d").to_string()
  } else {
    dt.format("%Y-%m-%d %H:%M").to_string()
  }
}

fn parse_date_string(raw: &str) -> Option<i64> {
  let trimmed = raw.trim();
  if trimmed.is_empty() {
    return None;
  }
  if let Ok(dt) = DateTime::parse_from_rfc3339(trimmed) {
    return Some(dt.timestamp());
  }
  if let Ok(naive) = NaiveDate::parse_from_str(trimmed, "%Y-%m-%d") {
    return naive
      .and_hms_opt(0, 0, 0)
      .map(|dt| dt.and_utc().timestamp());
  }
  if let Ok(num) = trimmed.parse::<i64>() {
    return Some(num);
  }
  None
}

#[derive(Debug, Clone, PartialEq)]
enum Token {
  Number(f64),
  String(String),
  Ident(String),
  Plus,
  Minus,
  Star,
  Slash,
  Percent,
  Caret,
  Bang,
  EqEq,
  NotEq,
  Lt,
  LtEq,
  Gt,
  GtEq,
  AndAnd,
  OrOr,
  LParen,
  RParen,
  Comma,
  Question,
  Colon,
  Eof,
}

fn tokenize(input: &str) -> Result<Vec<Token>, String> {
  let mut tokens = Vec::new();
  let chars: Vec<char> = input.chars().collect();
  let mut i = 0;

  while i < chars.len() {
    let ch = chars[i];
    if ch.is_whitespace() {
      i += 1;
      continue;
    }

    match ch {
      '+' => {
        tokens.push(Token::Plus);
        i += 1;
      },
      '-' => {
        tokens.push(Token::Minus);
        i += 1;
      },
      '*' => {
        tokens.push(Token::Star);
        i += 1;
      },
      '/' => {
        tokens.push(Token::Slash);
        i += 1;
      },
      '%' => {
        tokens.push(Token::Percent);
        i += 1;
      },
      '^' => {
        tokens.push(Token::Caret);
        i += 1;
      },
      '(' => {
        tokens.push(Token::LParen);
        i += 1;
      },
      ')' => {
        tokens.push(Token::RParen);
        i += 1;
      },
      ',' => {
        tokens.push(Token::Comma);
        i += 1;
      },
      '?' => {
        tokens.push(Token::Question);
        i += 1;
      },
      ':' => {
        tokens.push(Token::Colon);
        i += 1;
      },
      '!' => {
        if i + 1 < chars.len() && chars[i + 1] == '=' {
          tokens.push(Token::NotEq);
          i += 2;
        } else {
          tokens.push(Token::Bang);
          i += 1;
        }
      },
      '=' => {
        if i + 1 < chars.len() && chars[i + 1] == '=' {
          tokens.push(Token::EqEq);
          i += 2;
        } else {
          tokens.push(Token::EqEq);
          i += 1;
        }
      },
      '<' => {
        if i + 1 < chars.len() && chars[i + 1] == '=' {
          tokens.push(Token::LtEq);
          i += 2;
        } else {
          tokens.push(Token::Lt);
          i += 1;
        }
      },
      '>' => {
        if i + 1 < chars.len() && chars[i + 1] == '=' {
          tokens.push(Token::GtEq);
          i += 2;
        } else {
          tokens.push(Token::Gt);
          i += 1;
        }
      },
      '&' => {
        if i + 1 < chars.len() && chars[i + 1] == '&' {
          tokens.push(Token::AndAnd);
          i += 2;
        } else {
          return Err("Unexpected '&'; use '&&' or 'and'".to_string());
        }
      },
      '|' => {
        if i + 1 < chars.len() && chars[i + 1] == '|' {
          tokens.push(Token::OrOr);
          i += 2;
        } else {
          return Err("Unexpected '|'; use '||' or 'or'".to_string());
        }
      },
      '"' | '\'' => {
        let quote = ch;
        i += 1;
        let mut s = String::new();
        let mut closed = false;
        while i < chars.len() {
          let c = chars[i];
          if c == '\\' && i + 1 < chars.len() {
            let escaped = match chars[i + 1] {
              'n' => '\n',
              't' => '\t',
              '\\' => '\\',
              '"' => '"',
              '\'' => '\'',
              other => other,
            };
            s.push(escaped);
            i += 2;
          } else if c == quote {
            i += 1;
            closed = true;
            break;
          } else {
            s.push(c);
            i += 1;
          }
        }
        if !closed {
          return Err("Unterminated string literal".to_string());
        }
        tokens.push(Token::String(s));
      },
      c if c.is_ascii_digit() || c == '.' => {
        let start = i;
        let mut has_dot = c == '.';
        i += 1;
        while i < chars.len() {
          let nc = chars[i];
          if nc.is_ascii_digit() {
            i += 1;
          } else if nc == '.' && !has_dot {
            has_dot = true;
            i += 1;
          } else {
            break;
          }
        }
        let slice: String = chars[start..i].iter().collect();
        let num = slice
          .parse::<f64>()
          .map_err(|_| format!("Invalid number literal '{}'", slice))?;
        tokens.push(Token::Number(num));
      },
      c if c.is_ascii_alphabetic() || c == '_' => {
        let start = i;
        i += 1;
        while i < chars.len() && (chars[i].is_ascii_alphanumeric() || chars[i] == '_') {
          i += 1;
        }
        let ident: String = chars[start..i].iter().collect();
        tokens.push(Token::Ident(ident));
      },
      other => {
        return Err(format!("Unexpected character '{}'", other));
      },
    }
  }

  tokens.push(Token::Eof);
  Ok(tokens)
}

#[derive(Debug, Clone)]
pub enum Expr {
  Literal(FormulaValue),
  Unary {
    op: UnaryOp,
    expr: Box<Expr>,
  },
  Binary {
    op: BinaryOp,
    left: Box<Expr>,
    right: Box<Expr>,
  },
  Ternary {
    cond: Box<Expr>,
    then_expr: Box<Expr>,
    else_expr: Box<Expr>,
  },
  Call {
    name: String,
    args: Vec<Expr>,
  },
}

#[derive(Debug, Clone, Copy)]
pub enum UnaryOp {
  Neg,
  Not,
}

#[derive(Debug, Clone, Copy)]
pub enum BinaryOp {
  Add,
  Sub,
  Mul,
  Div,
  Mod,
  Pow,
  Eq,
  NotEq,
  Lt,
  LtEq,
  Gt,
  GtEq,
  And,
  Or,
}

struct Parser {
  tokens: Vec<Token>,
  pos: usize,
}

impl Parser {
  fn new(tokens: Vec<Token>) -> Self {
    Self { tokens, pos: 0 }
  }

  fn peek(&self) -> &Token {
    self.tokens.get(self.pos).unwrap_or(&Token::Eof)
  }

  fn advance(&mut self) -> Token {
    let tok = self.peek().clone();
    if self.pos < self.tokens.len() {
      self.pos += 1;
    }
    tok
  }

  fn parse(&mut self) -> Result<Expr, String> {
    let expr = self.parse_ternary()?;
    if *self.peek() != Token::Eof {
      return Err("Unexpected trailing tokens in formula".to_string());
    }
    Ok(expr)
  }

  fn parse_ternary(&mut self) -> Result<Expr, String> {
    let cond = self.parse_or()?;
    if matches!(self.peek(), Token::Question) {
      self.advance();
      let then_expr = self.parse_ternary()?;
      if !matches!(self.peek(), Token::Colon) {
        return Err("Expected ':' in conditional expression".to_string());
      }
      self.advance();
      let else_expr = self.parse_ternary()?;
      return Ok(Expr::Ternary {
        cond: Box::new(cond),
        then_expr: Box::new(then_expr),
        else_expr: Box::new(else_expr),
      });
    }
    Ok(cond)
  }

  fn parse_or(&mut self) -> Result<Expr, String> {
    let mut left = self.parse_and()?;
    loop {
      let is_or = matches!(self.peek(), Token::OrOr)
        || matches!(self.peek(), Token::Ident(id) if id.eq_ignore_ascii_case("or"));
      if !is_or {
        break;
      }
      self.advance();
      let right = self.parse_and()?;
      left = Expr::Binary {
        op: BinaryOp::Or,
        left: Box::new(left),
        right: Box::new(right),
      };
    }
    Ok(left)
  }

  fn parse_and(&mut self) -> Result<Expr, String> {
    let mut left = self.parse_equality()?;
    loop {
      let is_and = matches!(self.peek(), Token::AndAnd)
        || matches!(self.peek(), Token::Ident(id) if id.eq_ignore_ascii_case("and"));
      if !is_and {
        break;
      }
      self.advance();
      let right = self.parse_equality()?;
      left = Expr::Binary {
        op: BinaryOp::And,
        left: Box::new(left),
        right: Box::new(right),
      };
    }
    Ok(left)
  }

  fn parse_equality(&mut self) -> Result<Expr, String> {
    let mut left = self.parse_comparison()?;
    loop {
      let op = match self.peek() {
        Token::EqEq => BinaryOp::Eq,
        Token::NotEq => BinaryOp::NotEq,
        _ => break,
      };
      self.advance();
      let right = self.parse_comparison()?;
      left = Expr::Binary {
        op,
        left: Box::new(left),
        right: Box::new(right),
      };
    }
    Ok(left)
  }

  fn parse_comparison(&mut self) -> Result<Expr, String> {
    let mut left = self.parse_add_sub()?;
    loop {
      let op = match self.peek() {
        Token::Lt => BinaryOp::Lt,
        Token::LtEq => BinaryOp::LtEq,
        Token::Gt => BinaryOp::Gt,
        Token::GtEq => BinaryOp::GtEq,
        _ => break,
      };
      self.advance();
      let right = self.parse_add_sub()?;
      left = Expr::Binary {
        op,
        left: Box::new(left),
        right: Box::new(right),
      };
    }
    Ok(left)
  }

  fn parse_add_sub(&mut self) -> Result<Expr, String> {
    let mut left = self.parse_mul_div()?;
    loop {
      let op = match self.peek() {
        Token::Plus => BinaryOp::Add,
        Token::Minus => BinaryOp::Sub,
        _ => break,
      };
      self.advance();
      let right = self.parse_mul_div()?;
      left = Expr::Binary {
        op,
        left: Box::new(left),
        right: Box::new(right),
      };
    }
    Ok(left)
  }

  fn parse_mul_div(&mut self) -> Result<Expr, String> {
    let mut left = self.parse_pow()?;
    loop {
      let op = match self.peek() {
        Token::Star => BinaryOp::Mul,
        Token::Slash => BinaryOp::Div,
        Token::Percent => BinaryOp::Mod,
        _ => break,
      };
      self.advance();
      let right = self.parse_pow()?;
      left = Expr::Binary {
        op,
        left: Box::new(left),
        right: Box::new(right),
      };
    }
    Ok(left)
  }

  fn parse_pow(&mut self) -> Result<Expr, String> {
    let base = self.parse_unary()?;
    if matches!(self.peek(), Token::Caret) {
      self.advance();
      let exp = self.parse_pow()?;
      return Ok(Expr::Binary {
        op: BinaryOp::Pow,
        left: Box::new(base),
        right: Box::new(exp),
      });
    }
    Ok(base)
  }

  fn parse_unary(&mut self) -> Result<Expr, String> {
    match self.peek() {
      Token::Minus => {
        self.advance();
        Ok(Expr::Unary {
          op: UnaryOp::Neg,
          expr: Box::new(self.parse_unary()?),
        })
      },
      Token::Bang => {
        self.advance();
        Ok(Expr::Unary {
          op: UnaryOp::Not,
          expr: Box::new(self.parse_unary()?),
        })
      },
      Token::Ident(id) if id.eq_ignore_ascii_case("not") => {
        self.advance();
        Ok(Expr::Unary {
          op: UnaryOp::Not,
          expr: Box::new(self.parse_unary()?),
        })
      },
      _ => self.parse_primary(),
    }
  }

  fn parse_primary(&mut self) -> Result<Expr, String> {
    match self.advance() {
      Token::Number(n) => Ok(Expr::Literal(FormulaValue::Number(n))),
      Token::String(s) => Ok(Expr::Literal(FormulaValue::Text(s))),
      Token::LParen => {
        let inner = self.parse_ternary()?;
        if !matches!(self.peek(), Token::RParen) {
          return Err("Missing closing ')'".to_string());
        }
        self.advance();
        Ok(inner)
      },
      Token::Ident(name) => {
        if matches!(self.peek(), Token::LParen) {
          self.advance();
          let mut args = Vec::new();
          if !matches!(self.peek(), Token::RParen) {
            loop {
              args.push(self.parse_ternary()?);
              if matches!(self.peek(), Token::Comma) {
                self.advance();
              } else {
                break;
              }
            }
          }
          if !matches!(self.peek(), Token::RParen) {
            return Err(format!("Missing ')' after arguments to '{}'", name));
          }
          self.advance();
          Ok(Expr::Call { name, args })
        } else if name.eq_ignore_ascii_case("true") {
          Ok(Expr::Literal(FormulaValue::Bool(true)))
        } else if name.eq_ignore_ascii_case("false") {
          Ok(Expr::Literal(FormulaValue::Bool(false)))
        } else if name.eq_ignore_ascii_case("null") || name.eq_ignore_ascii_case("empty_val") {
          Ok(Expr::Literal(FormulaValue::Null))
        } else if name.eq_ignore_ascii_case("pi") {
          Ok(Expr::Literal(FormulaValue::Number(std::f64::consts::PI)))
        } else if name.eq_ignore_ascii_case("e") {
          Ok(Expr::Literal(FormulaValue::Number(std::f64::consts::E)))
        } else {
          Err(format!(
            "Unknown identifier '{}'. Wrap property names in prop(\"...\")",
            name
          ))
        }
      },
      _ => Err("Unexpected token or empty expression".to_string()),
    }
  }
}

pub fn parse_formula(expression: &str) -> Result<Expr, String> {
  let trimmed = expression.trim();
  if trimmed.is_empty() {
    return Ok(Expr::Literal(FormulaValue::Null));
  }
  let tokens = tokenize(trimmed)?;
  Parser::new(tokens).parse()
}

pub trait FormulaContext {
  fn resolve_property(&mut self, name: &str) -> Result<FormulaValue, String>;
  fn now_utc(&self) -> DateTime<Utc> {
    Utc::now()
  }
}

pub struct StaticFormulaContext {
  values: HashMap<String, FormulaValue>,
}

impl StaticFormulaContext {
  pub fn new(values: HashMap<String, FormulaValue>) -> Self {
    Self { values }
  }
}

impl FormulaContext for StaticFormulaContext {
  fn resolve_property(&mut self, name: &str) -> Result<FormulaValue, String> {
    if let Some(v) = self.values.get(name) {
      return Ok(v.clone());
    }
    let lower = name.trim().to_lowercase();
    for (k, v) in &self.values {
      if k.trim().to_lowercase() == lower {
        return Ok(v.clone());
      }
    }
    Ok(FormulaValue::Null)
  }
}

pub struct RowFormulaContext<'a> {
  pub fields: &'a [Field],
  pub cells_by_field_id: &'a HashMap<String, Cell>,
  pub created_at: i64,
  pub modified_at: i64,
  pub visiting: HashSet<String>,
}

impl<'a> RowFormulaContext<'a> {
  pub fn new(
    fields: &'a [Field],
    cells_by_field_id: &'a HashMap<String, Cell>,
    created_at: i64,
    modified_at: i64,
  ) -> Self {
    Self {
      fields,
      cells_by_field_id,
      created_at,
      modified_at,
      visiting: HashSet::new(),
    }
  }

  pub fn evaluate_field(&mut self, field: &Field) -> Result<FormulaValue, String> {
    let field_type = FieldType::from(field.field_type);
    if field_type == FieldType::Formula {
      if !self.visiting.insert(field.id.clone()) {
        return Err(format!("Circular reference at '{}'", field.name));
      }
      let expr_str = field
        .get_type_option::<FormulaTypeOption>(FieldType::Formula)
        .map(|o| o.expression)
        .unwrap_or_default();
      let res = parse_formula(&expr_str).and_then(|ast| eval_ast(&ast, self));
      self.visiting.remove(&field.id);
      return res;
    }

    if field_type == FieldType::CreatedTime {
      return Ok(FormulaValue::Date(self.created_at));
    }
    if field_type == FieldType::LastEditedTime {
      return Ok(FormulaValue::Date(self.modified_at));
    }

    let Some(cell) = self.cells_by_field_id.get(&field.id) else {
      return Ok(FormulaValue::Null);
    };

    Ok(cell_to_formula_value(field, cell))
  }
}

impl<'a> FormulaContext for RowFormulaContext<'a> {
  fn resolve_property(&mut self, name: &str) -> Result<FormulaValue, String> {
    let trimmed = name.trim();
    let target = self
      .fields
      .iter()
      .find(|f| f.name == trimmed)
      .or_else(|| {
        self
          .fields
          .iter()
          .find(|f| f.name.trim().eq_ignore_ascii_case(trimmed))
      })
      .cloned();

    let Some(field) = target else {
      return Err(format!("Property '{}' not found", name));
    };

    self.evaluate_field(&field)
  }
}

pub fn cell_to_formula_value(field: &Field, cell: &Cell) -> FormulaValue {
  let field_type = FieldType::from(field.field_type);
  match field_type {
    FieldType::Number => {
      let s = stringify_cell(cell, field);
      if let Ok(n) = s.trim().parse::<f64>() {
        FormulaValue::Number(n)
      } else {
        FormulaValue::Null
      }
    },
    FieldType::Checkbox => FormulaValue::Bool(CheckboxCellDataPB::from(cell).is_checked),
    FieldType::DateTime => match DateCellData::from(cell).timestamp {
      Some(ts) => FormulaValue::Date(ts),
      None => FormulaValue::Null,
    },
    FieldType::CreatedTime | FieldType::LastEditedTime => {
      match TimestampCellData::from(cell).timestamp {
        Some(ts) => FormulaValue::Date(ts),
        None => FormulaValue::Null,
      }
    },
    FieldType::Rollup => {
      let data = RollupCellData::from(cell);
      if let Some(num) = data.numeric {
        FormulaValue::Number(num)
      } else if data.display.is_empty() {
        FormulaValue::Null
      } else {
        FormulaValue::Text(data.display)
      }
    },
    FieldType::Formula => {
      let data = collab_database::fields::formula_type_option::FormulaCellData::from(cell);
      if let Some(num) = data.numeric {
        FormulaValue::Number(num)
      } else if data.display.is_empty() {
        FormulaValue::Null
      } else {
        FormulaValue::Text(data.display)
      }
    },
    _ => {
      let s = stringify_cell(cell, field);
      if s.is_empty() {
        FormulaValue::Null
      } else {
        FormulaValue::Text(s)
      }
    },
  }
}

pub fn evaluate_formula_to_cell_data<C: FormulaContext>(
  expression: &str,
  ctx: &mut C,
) -> FormulaCellData {
  match parse_formula(expression).and_then(|ast| eval_ast(&ast, ctx)) {
    Ok(val) => val.to_cell_data(),
    Err(err) => FormulaCellData::error(err),
  }
}

pub fn eval_ast<C: FormulaContext>(expr: &Expr, ctx: &mut C) -> Result<FormulaValue, String> {
  match expr {
    Expr::Literal(v) => Ok(v.clone()),
    Expr::Unary { op, expr } => {
      let val = eval_ast(expr, ctx)?;
      match op {
        UnaryOp::Neg => Ok(FormulaValue::Number(-val.as_number()?)),
        UnaryOp::Not => Ok(FormulaValue::Bool(!val.as_bool())),
      }
    },
    Expr::Ternary {
      cond,
      then_expr,
      else_expr,
    } => {
      if eval_ast(cond, ctx)?.as_bool() {
        eval_ast(then_expr, ctx)
      } else {
        eval_ast(else_expr, ctx)
      }
    },
    Expr::Binary { op, left, right } => {
      // Short-circuit boolean operators
      match op {
        BinaryOp::And => {
          if !eval_ast(left, ctx)?.as_bool() {
            return Ok(FormulaValue::Bool(false));
          }
          return Ok(FormulaValue::Bool(eval_ast(right, ctx)?.as_bool()));
        },
        BinaryOp::Or => {
          if eval_ast(left, ctx)?.as_bool() {
            return Ok(FormulaValue::Bool(true));
          }
          return Ok(FormulaValue::Bool(eval_ast(right, ctx)?.as_bool()));
        },
        _ => {},
      }

      let l = eval_ast(left, ctx)?;
      let r = eval_ast(right, ctx)?;
      match op {
        BinaryOp::Add => match (&l, &r) {
          (FormulaValue::Text(_), _) | (_, FormulaValue::Text(_)) => {
            Ok(FormulaValue::Text(format!("{}{}", l.as_text(), r.as_text())))
          },
          _ => Ok(FormulaValue::Number(l.as_number()? + r.as_number()?)),
        },
        BinaryOp::Sub => Ok(FormulaValue::Number(l.as_number()? - r.as_number()?)),
        BinaryOp::Mul => Ok(FormulaValue::Number(l.as_number()? * r.as_number()?)),
        BinaryOp::Div => {
          let denom = r.as_number()?;
          if denom.abs() < 1e-12 {
            return Err("Division by zero".to_string());
          }
          Ok(FormulaValue::Number(l.as_number()? / denom))
        },
        BinaryOp::Mod => {
          let denom = r.as_number()?;
          if denom.abs() < 1e-12 {
            return Err("Modulo by zero".to_string());
          }
          Ok(FormulaValue::Number(l.as_number()? % denom))
        },
        BinaryOp::Pow => Ok(FormulaValue::Number(l.as_number()?.powf(r.as_number()?))),
        BinaryOp::Eq => Ok(FormulaValue::Bool(values_equal(&l, &r))),
        BinaryOp::NotEq => Ok(FormulaValue::Bool(!values_equal(&l, &r))),
        BinaryOp::Lt => compare_values(&l, &r).map(|o| FormulaValue::Bool(o.is_lt())),
        BinaryOp::LtEq => compare_values(&l, &r).map(|o| FormulaValue::Bool(o.is_le())),
        BinaryOp::Gt => compare_values(&l, &r).map(|o| FormulaValue::Bool(o.is_gt())),
        BinaryOp::GtEq => compare_values(&l, &r).map(|o| FormulaValue::Bool(o.is_ge())),
        BinaryOp::And | BinaryOp::Or => unreachable!(),
      }
    },
    Expr::Call { name, args } => eval_call(name, args, ctx),
  }
}

fn values_equal(l: &FormulaValue, r: &FormulaValue) -> bool {
  match (l, r) {
    (FormulaValue::Null, FormulaValue::Null) => true,
    (FormulaValue::Number(a), FormulaValue::Number(b)) => (a - b).abs() < 1e-9,
    (FormulaValue::Bool(a), FormulaValue::Bool(b)) => a == b,
    (FormulaValue::Date(a), FormulaValue::Date(b)) => a == b,
    _ => l.as_text() == r.as_text(),
  }
}

fn compare_values(l: &FormulaValue, r: &FormulaValue) -> Result<std::cmp::Ordering, String> {
  match (l, r) {
    (FormulaValue::Number(a), FormulaValue::Number(b)) => {
      Ok(a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal))
    },
    (FormulaValue::Date(a), FormulaValue::Date(b)) => Ok(a.cmp(b)),
    (FormulaValue::Text(a), FormulaValue::Text(b)) => Ok(a.cmp(b)),
    (FormulaValue::Null, FormulaValue::Null) => Ok(std::cmp::Ordering::Equal),
    _ => {
      if let (Ok(a), Ok(b)) = (l.as_number(), r.as_number()) {
        Ok(a.partial_cmp(&b).unwrap_or(std::cmp::Ordering::Equal))
      } else {
        Ok(l.as_text().cmp(&r.as_text()))
      }
    },
  }
}

fn eval_call<C: FormulaContext>(
  name: &str,
  args: &[Expr],
  ctx: &mut C,
) -> Result<FormulaValue, String> {
  let fname = name.to_lowercase();
  if fname == "prop" {
    if args.len() != 1 {
      return Err("prop() takes 1 argument".to_string());
    }
    let prop_name = eval_ast(&args[0], ctx)?.as_text();
    return ctx.resolve_property(&prop_name);
  }

  if fname == "if" {
    if args.len() != 3 {
      return Err("if() takes 3 arguments".to_string());
    }
    return if eval_ast(&args[0], ctx)?.as_bool() {
      eval_ast(&args[1], ctx)
    } else {
      eval_ast(&args[2], ctx)
    };
  }

  // Eagerly evaluate arguments for regular functions
  let mut vals = Vec::with_capacity(args.len());
  for arg in args {
    vals.push(eval_ast(arg, ctx)?);
  }

  match fname.as_str() {
    "not" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Bool(!vals[0].as_bool()))
    },
    "and" => Ok(FormulaValue::Bool(vals.iter().all(|v| v.as_bool()))),
    "or" => Ok(FormulaValue::Bool(vals.iter().any(|v| v.as_bool()))),
    "empty" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Bool(vals[0].is_empty()))
    },
    "concat" => Ok(FormulaValue::Text(
      vals.iter().map(|v| v.as_text()).collect::<Vec<_>>().join(""),
    )),
    "join" => {
      if vals.is_empty() {
        return Ok(FormulaValue::Text(String::new()));
      }
      let sep = vals[0].as_text();
      let rest: Vec<String> = vals[1..]
        .iter()
        .map(|v| v.as_text())
        .filter(|s| !s.is_empty())
        .collect();
      Ok(FormulaValue::Text(rest.join(&sep)))
    },
    "length" | "len" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Number(vals[0].as_text().chars().count() as f64))
    },
    "lower" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Text(vals[0].as_text().to_lowercase()))
    },
    "upper" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Text(vals[0].as_text().to_uppercase()))
    },
    "trim" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Text(vals[0].as_text().trim().to_string()))
    },
    "contains" => {
      check_arity(&fname, &vals, 2)?;
      Ok(FormulaValue::Bool(
        vals[0]
          .as_text()
          .to_lowercase()
          .contains(&vals[1].as_text().to_lowercase()),
      ))
    },
    "startswith" => {
      check_arity(&fname, &vals, 2)?;
      Ok(FormulaValue::Bool(
        vals[0].as_text().starts_with(&vals[1].as_text()),
      ))
    },
    "endswith" => {
      check_arity(&fname, &vals, 2)?;
      Ok(FormulaValue::Bool(
        vals[0].as_text().ends_with(&vals[1].as_text()),
      ))
    },
    "replace" => {
      check_arity(&fname, &vals, 3)?;
      Ok(FormulaValue::Text(vals[0].as_text().replacen(
        &vals[1].as_text(),
        &vals[2].as_text(),
        1,
      )))
    },
    "replaceall" => {
      check_arity(&fname, &vals, 3)?;
      Ok(FormulaValue::Text(
        vals[0]
          .as_text()
          .replace(&vals[1].as_text(), &vals[2].as_text()),
      ))
    },
    "slice" => {
      if vals.len() < 2 || vals.len() > 3 {
        return Err("slice() takes 2 or 3 arguments".to_string());
      }
      let chars: Vec<char> = vals[0].as_text().chars().collect();
      let len = chars.len() as isize;
      let start = (vals[1].as_number()? as isize).clamp(0, len) as usize;
      let end = if vals.len() == 3 {
        (vals[2].as_number()? as isize).clamp(start as isize, len) as usize
      } else {
        chars.len()
      };
      Ok(FormulaValue::Text(chars[start..end].iter().collect()))
    },
    "format" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Text(vals[0].as_text()))
    },
    "tonumber" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Number(vals[0].as_number()?))
    },
    "round" => {
      if vals.is_empty() || vals.len() > 2 {
        return Err("round() takes 1 or 2 arguments".to_string());
      }
      let n = vals[0].as_number()?;
      let digits = if vals.len() == 2 {
        vals[1].as_number()? as i32
      } else {
        0
      };
      let factor = 10f64.powi(digits.clamp(0, 10));
      Ok(FormulaValue::Number((n * factor).round() / factor))
    },
    "floor" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Number(vals[0].as_number()?.floor()))
    },
    "ceil" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Number(vals[0].as_number()?.ceil()))
    },
    "abs" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Number(vals[0].as_number()?.abs()))
    },
    "sqrt" => {
      check_arity(&fname, &vals, 1)?;
      let n = vals[0].as_number()?;
      if n < 0.0 {
        return Err("sqrt() of negative number".to_string());
      }
      Ok(FormulaValue::Number(n.sqrt()))
    },
    "pow" => {
      check_arity(&fname, &vals, 2)?;
      Ok(FormulaValue::Number(
        vals[0].as_number()?.powf(vals[1].as_number()?),
      ))
    },
    "mod" => {
      check_arity(&fname, &vals, 2)?;
      let denom = vals[1].as_number()?;
      if denom.abs() < 1e-12 {
        return Err("Modulo by zero".to_string());
      }
      Ok(FormulaValue::Number(vals[0].as_number()? % denom))
    },
    "min" => {
      if vals.is_empty() {
        return Err("min() requires at least 1 argument".to_string());
      }
      let mut best = vals[0].as_number()?;
      for v in &vals[1..] {
        best = best.min(v.as_number()?);
      }
      Ok(FormulaValue::Number(best))
    },
    "max" => {
      if vals.is_empty() {
        return Err("max() requires at least 1 argument".to_string());
      }
      let mut best = vals[0].as_number()?;
      for v in &vals[1..] {
        best = best.max(v.as_number()?);
      }
      Ok(FormulaValue::Number(best))
    },
    "sum" => {
      let mut total = 0.0;
      for v in &vals {
        total += v.as_number()?;
      }
      Ok(FormulaValue::Number(total))
    },
    "mean" | "avg" => {
      if vals.is_empty() {
        return Ok(FormulaValue::Number(0.0));
      }
      let mut total = 0.0;
      for v in &vals {
        total += v.as_number()?;
      }
      Ok(FormulaValue::Number(total / vals.len() as f64))
    },
    "now" => {
      check_arity(&fname, &vals, 0)?;
      Ok(FormulaValue::Date(ctx.now_utc().timestamp()))
    },
    "today" => {
      check_arity(&fname, &vals, 0)?;
      let today = ctx
        .now_utc()
        .date_naive()
        .and_hms_opt(0, 0, 0)
        .map(|dt| dt.and_utc().timestamp())
        .unwrap_or_else(|| ctx.now_utc().timestamp());
      Ok(FormulaValue::Date(today))
    },
    "timestamp" => {
      check_arity(&fname, &vals, 1)?;
      Ok(FormulaValue::Number(vals[0].as_timestamp()? as f64))
    },
    "dateadd" | "datesubtract" => {
      check_arity(&fname, &vals, 3)?;
      let ts = vals[0].as_timestamp()?;
      let mut amount = vals[1].as_number()?.round() as i64;
      if fname == "datesubtract" {
        amount = -amount;
      }
      let unit = vals[2].as_text().to_lowercase();
      let new_ts = add_date_unit(ts, amount, &unit)?;
      Ok(FormulaValue::Date(new_ts))
    },
    "datebetween" => {
      check_arity(&fname, &vals, 3)?;
      let t1 = vals[0].as_timestamp()?;
      let t2 = vals[1].as_timestamp()?;
      let unit = vals[2].as_text().to_lowercase();
      let diff_secs = (t1 - t2) as f64;
      let val = match unit.trim_end_matches('s') {
        "second" => diff_secs,
        "minute" => diff_secs / 60.0,
        "hour" => diff_secs / 3600.0,
        "day" => diff_secs / 86400.0,
        "week" => diff_secs / (86400.0 * 7.0),
        "month" => diff_secs / (86400.0 * 30.4375),
        "year" => diff_secs / (86400.0 * 365.25),
        other => return Err(format!("Unsupported date unit '{}'", other)),
      };
      Ok(FormulaValue::Number(val.trunc()))
    },
    "formatdate" => {
      if vals.is_empty() || vals.len() > 2 {
        return Err("formatDate() takes 1 or 2 arguments".to_string());
      }
      let ts = vals[0].as_timestamp()?;
      let fmt = vals.get(1).map(|v| v.as_text());
      Ok(FormulaValue::Text(format_timestamp(ts, fmt.as_deref())))
    },
    "year" => {
      check_arity(&fname, &vals, 1)?;
      let ts = vals[0].as_timestamp()?;
      let dt = DateTime::from_timestamp(ts, 0).ok_or("Invalid date")?;
      Ok(FormulaValue::Number(dt.year() as f64))
    },
    "month" => {
      check_arity(&fname, &vals, 1)?;
      let ts = vals[0].as_timestamp()?;
      let dt = DateTime::from_timestamp(ts, 0).ok_or("Invalid date")?;
      Ok(FormulaValue::Number(dt.month() as f64))
    },
    "day" => {
      check_arity(&fname, &vals, 1)?;
      let ts = vals[0].as_timestamp()?;
      let dt = DateTime::from_timestamp(ts, 0).ok_or("Invalid date")?;
      Ok(FormulaValue::Number(dt.day() as f64))
    },
    _ => Err(format!("Unknown function '{}'", name)),
  }
}

fn check_arity(name: &str, vals: &[FormulaValue], expected: usize) -> Result<(), String> {
  if vals.len() != expected {
    Err(format!(
      "{}() expects {} argument(s), got {}",
      name,
      expected,
      vals.len()
    ))
  } else {
    Ok(())
  }
}

fn add_date_unit(ts: i64, amount: i64, unit: &str) -> Result<i64, String> {
  let dt = DateTime::from_timestamp(ts, 0).ok_or("Invalid timestamp")?;
  match unit.trim_end_matches('s') {
    "second" => Ok((dt + Duration::seconds(amount)).timestamp()),
    "minute" => Ok((dt + Duration::minutes(amount)).timestamp()),
    "hour" => Ok((dt + Duration::hours(amount)).timestamp()),
    "day" => Ok((dt + Duration::days(amount)).timestamp()),
    "week" => Ok((dt + Duration::weeks(amount)).timestamp()),
    "month" => {
      let total_months = (dt.year() * 12 + (dt.month0() as i32)) + amount as i32;
      let new_year = total_months.div_euclid(12);
      let new_month = (total_months.rem_euclid(12) + 1) as u32;
      let day = dt.day().min(days_in_month(new_year, new_month));
      let nd = NaiveDate::from_ymd_opt(new_year, new_month, day).ok_or("Date overflow")?;
      Ok(
        nd.and_hms_opt(dt.hour(), dt.minute(), dt.second())
          .ok_or("Time overflow")?
          .and_utc()
          .timestamp(),
      )
    },
    "year" => {
      let new_year = dt.year() + amount as i32;
      let day = dt.day().min(days_in_month(new_year, dt.month()));
      let nd = NaiveDate::from_ymd_opt(new_year, dt.month(), day).ok_or("Date overflow")?;
      Ok(
        nd.and_hms_opt(dt.hour(), dt.minute(), dt.second())
          .ok_or("Time overflow")?
          .and_utc()
          .timestamp(),
      )
    },
    other => Err(format!("Unsupported date unit '{}'", other)),
  }
}

fn days_in_month(year: i32, month: u32) -> u32 {
  let next_month = if month == 12 {
    NaiveDate::from_ymd_opt(year + 1, 1, 1)
  } else {
    NaiveDate::from_ymd_opt(year, month + 1, 1)
  };
  next_month
    .and_then(|d| d.pred_opt())
    .map(|d| d.day())
    .unwrap_or(28)
}
