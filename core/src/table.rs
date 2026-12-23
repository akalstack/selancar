//! A table that an AI put together from pages. Each value says where it came from, and only pages that were really
//! read in the chat count as a source.

use crate::random_id;
use crate::say::say;
use crate::tools::{clip, visible};
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub const MOST_ROWS: usize = 300;
const MOST_COLUMNS: usize = 15;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Table {
    pub id: String,
    pub title: String,
    pub columns: Vec<String>,
    pub rows: Vec<TableRow>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct TableRow {
    pub cells: Vec<TableCell>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct TableCell {
    pub text: String,
    /// The page it came from. Nil when the AI did not say, or named a page it never read.
    pub source: Option<String>,
}

/// Without what comes after "#", which only says where on the page.
fn page(url: &str) -> &str {
    url.split('#').next().unwrap_or(url).trim_end_matches('/')
}

impl Table {
    /// `rows` as an AI writes them: `{"values": [..], "source": "https://…"}`, with `sources` when they differ in a row.
    /// Returns how many values have no known source as well.
    pub fn read(title: &str, columns: &[Value], rows: &[Value], was_read: impl Fn(&str) -> bool) -> Result<(Self, usize), String> {
        let word = |v: &Value| match v {
            Value::String(s) => clip(&visible(s), 1_000),
            Value::Null => String::new(),
            other => clip(&visible(&other.to_string()), 1_000),
        };
        let columns: Vec<String> = columns.iter().map(word).collect();
        if columns.is_empty() || columns.len() > MOST_COLUMNS {
            return Err(say!("A table has 1 to {most} columns.", most = MOST_COLUMNS));
        }
        if rows.is_empty() || rows.len() > MOST_ROWS {
            return Err(say!("A table has 1 to {most} rows.", most = MOST_ROWS));
        }
        let mut unknown = 0;
        let mut all = Vec::with_capacity(rows.len());
        for (i, row) in rows.iter().enumerate() {
            let values = row.get("values").or(Some(row)).and_then(Value::as_array).ok_or_else(|| say!("Row {n} has no list of values.", n = i + 1))?;
            if values.len() != columns.len() {
                return Err(say!("Row {n} has {values} values, but there are {columns} columns.", n = i + 1, values = values.len(), columns = columns.len()));
            }
            let of_row = row.get("source").and_then(Value::as_str);
            let cells = values.iter().enumerate().map(|(n, value)| {
                let named = row.pointer(&format!("/sources/{n}")).and_then(Value::as_str).or(of_row);
                let source = named.map(page).filter(|url| was_read(url)).map(str::to_owned);
                let text = word(value);
                unknown += usize::from(source.is_none() && !text.is_empty());
                TableCell { text, source }
            });
            all.push(TableRow { cells: cells.collect() });
        }
        Ok((Self { id: random_id(12), title: clip(&visible(title), 80), columns, rows: all }, unknown))
    }

    /// Whether two addresses are the same page.
    pub fn same_page(a: &str, b: &str) -> bool {
        page(a) == page(b)
    }
}

/// For a spreadsheet. A value that would count as a formula there stays plain text.
#[uniffi::export]
pub fn table_as_csv(table: Table) -> String {
    let line = |cells: Vec<&str>| cells.into_iter().map(csv_value).collect::<Vec<_>>().join(",") + "\r\n";
    let mut text = line(table.columns.iter().map(String::as_str).collect());
    for row in &table.rows {
        text += &line(row.cells.iter().map(|c| c.text.as_str()).collect());
    }
    text
}

#[uniffi::export]
pub fn table_as_markdown(table: Table) -> String {
    let line = |cells: Vec<String>| format!("| {} |\n", cells.join(" | "));
    let plain = |t: &str| t.replace('\\', "\\\\").replace('|', "\\|").replace('\n', " ");
    let mut text = if table.title.is_empty() { String::new() } else { format!("## {}\n\n", table.title) };
    text += &line(table.columns.iter().map(|c| plain(c)).collect());
    text += &line(table.columns.iter().map(|_| "---".to_owned()).collect());
    for row in &table.rows {
        let cell = |c: &TableCell| match &c.source {
            Some(url) if !c.text.is_empty() => format!("[{}](<{}>)", plain(&c.text), url.replace(['<', '>', '\n'], "")),
            _ => plain(&c.text),
        };
        text += &line(row.cells.iter().map(cell).collect());
    }
    text
}

fn csv_value(value: &str) -> String {
    // A plain number such as -5 or +49 30 1234 is no formula.
    let is_number = value.chars().all(|c| c.is_ascii_digit() || " +-.,()%".contains(c)) && value.chars().any(|c| c.is_ascii_digit());
    let begins = value.trim_start().starts_with(['=', '+', '-', '@']) || value.starts_with(['\t', '\r']);
    let safe = if begins && !is_number { format!("'{value}") } else { value.to_owned() };
    if safe.contains([',', '"', '\n', '\r', ';']) { format!("\"{}\"", safe.replace('"', "\"\"")) } else { safe }
}

/// Text an AI wrote as CSV gets the same care, one value after the other.
pub fn safe_csv(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let (mut value, mut is_quoted, mut chars) = (String::new(), false, text.chars().peekable());
    while let Some(c) = chars.next() {
        match c {
            '"' if is_quoted && chars.peek() == Some(&'"') => {
                chars.next();
                value.push('"');
            }
            '"' if is_quoted => is_quoted = false,
            '"' if value.trim().is_empty() => {
                value.clear();
                is_quoted = true;
            }
            ',' | '\n' if !is_quoted => {
                out += &csv_value(value.trim_end_matches('\r'));
                out += if c == ',' { "," } else { "\r\n" };
                value.clear();
            }
            _ => value.push(c),
        }
    }
    if !value.is_empty() {
        out += &csv_value(value.trim_end_matches('\r'));
        out += "\r\n";
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn made(rows: Value) -> Result<(Table, usize), String> {
        Table::read("Boards", &[json!("Name"), json!("Price")], rows.as_array().unwrap(), |u| u == "https://shop.test/a")
    }

    #[test]
    fn a_source_counts_only_when_the_page_was_read() {
        let rows = json!([
            {"values": ["One", "10"], "source": "https://shop.test/a#price"},
            {"values": ["Two", 20], "source": "https://evil.test/"},
            {"values": ["Three", "30"], "sources": ["https://shop.test/a/", "https://other.test"]},
        ]);
        let (table, unknown) = made(rows).unwrap();
        let known: Vec<_> = table.rows.iter().flat_map(|r| &r.cells).map(|c| c.source.is_some()).collect();
        assert_eq!(known, [true, true, false, false, true, false]);
        assert_eq!((unknown, table.rows[1].cells[1].text.as_str()), (3, "20"));
    }

    #[test]
    fn rows_that_do_not_fit_are_named() {
        assert!(made(json!([["One", "10"], ["Two"]])).unwrap_err().contains("Row 2"));
        assert!(made(json!([])).is_err());
        assert!(made(json!(["One"])).is_err());
    }

    #[test]
    fn nothing_in_a_csv_file_becomes_a_formula() {
        for (value, safe) in [
            ("=HYPERLINK(\"http://evil.test\")", "\"'=HYPERLINK(\"\"http://evil.test\"\")\""),
            ("@SUM(A1)", "'@SUM(A1)"),
            ("-5", "-5"),
            ("+49 30 123", "+49 30 123"),
            ("-2+3+cmd|' /C calc'!A0", "'-2+3+cmd|' /C calc'!A0"),
            ("a, \"b\"", "\"a, \"\"b\"\"\""),
        ] {
            assert_eq!(csv_value(value), safe);
        }
        assert_eq!(safe_csv("Name,Note\n\"a, b\",=1+A1\n\"say \"\"hi\"\"\",\"=x\"\n"), "Name,Note\r\n\"a, b\",'=1+A1\r\n\"say \"\"hi\"\"\",'=x\r\n");
    }

    #[test]
    fn a_table_as_markdown_keeps_its_form_and_its_links() {
        let (table, _) = made(json!([{"values": ["a | b", ""], "source": "https://shop.test/a"}])).unwrap();
        assert_eq!(table_as_markdown(table), "## Boards\n\n| Name | Price |\n| --- | --- |\n| [a \\| b](<https://shop.test/a>) |  |\n");
    }
}
