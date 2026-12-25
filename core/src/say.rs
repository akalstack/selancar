//! Everything the core writes for the person goes through here, so that it can be said in another language. The
//! English sentence stands where it is used, whole and with named blanks, and is what a translation is found by.
//! What only an AI reads stays English and does not come here.

/// One sentence: `say!("Open {site}?", site)` or `say!("Open {site}?", site = host(url))`.
macro_rules! say {
    ($text:literal $(, $name:ident $(= $value:expr)?)* $(,)?) => {
        $crate::say::sentence($text, &[$((stringify!($name), $crate::say::say!(@$name $($value)?))),*])
    };
    (@$name:ident) => { $name.to_string() };
    (@$name:ident $value:expr) => { $value.to_string() };
}

/// The same for a number of things, `{n}`: `count!(tabs.len(), "Closed 1 tab", "Closed {n} tabs")`. Both are whole
/// sentences, because the rest of one can change with the number too. A language file finds them by the second.
macro_rules! count {
    ($n:expr, $one:literal, $many:literal $(, $name:ident $(= $value:expr)?)* $(,)?) => {{
        let n = $n;
        let blanks = [("n", n.to_string()) $(, (stringify!($name), $crate::say::say!(@$name $($value)?)))*];
        $crate::say::counted(n == 1, $one, $many, &blanks)
    }};
}

/// What a step is called: while it runs, when it is done, and when it did not work.
macro_rules! step {
    ($doing:literal, $done:literal, $could_not:literal $(, $name:ident $(= $value:expr)?)* $(,)?) => {{
        let blanks = [$((stringify!($name), $crate::say::say!(@$name $($value)?))),*];
        let say = |text| $crate::say::sentence(text, &blanks);
        $crate::actions::StepWords { doing: say($doing), done: say($done), could_not: say($could_not) }
    }};
}

pub(crate) use {count, say, step};

use crate::language;

/// In the language of the app, with its values.
pub fn sentence(text: &str, blanks: &[(&str, String)]) -> String {
    language::words(text, None, |words| fill(words, blanks))
}

/// The same for a number of things, `{n}`, which is the first blank.
pub fn counted(is_one: bool, one: &str, many: &str, blanks: &[(&str, String)]) -> String {
    language::words(many, blanks.first().map(|(_, n)| n.as_str()), |words| fill(if is_one && std::ptr::eq(words, many) { one } else { words }, blanks))
}

/// Puts the values into the blanks. Whatever a value holds stays as it is, also when it looks like a blank.
pub fn fill(text: &str, blanks: &[(&str, String)]) -> String {
    let mut out = String::with_capacity(text.len() + blanks.iter().map(|(_, v)| v.len()).sum::<usize>());
    let mut rest = text;
    while let Some(start) = rest.find('{') {
        let Some(length) = rest[start..].find('}') else { break };
        let name = &rest[start + 1..start + length];
        // "from { to }" is no blank.
        if name.is_empty() || !name.chars().all(|c| c.is_ascii_lowercase() || c == '_') {
            out += &rest[..=start];
            rest = &rest[start + 1..];
            continue;
        }
        let value = blanks.iter().find(|(n, _)| *n == name).map(|(_, v)| v.as_str());
        debug_assert!(value.is_some(), "nothing for {{{name}}} in “{text}”");
        out += &rest[..start];
        out += value.unwrap_or(&rest[start..=start + length]);
        rest = &rest[start + length + 1..];
    }
    out + rest
}

/// "Monday, Tuesday and Friday"
pub fn list(all: &[String]) -> String {
    match all {
        [] => String::new(),
        [one] => one.clone(),
        [rest @ .., last] => say!("{first} and {last}", first = rest.join(", "), last),
    }
}

/// From 1 for Monday to 7 for Sunday.
pub fn weekday(day: u8) -> Option<String> {
    Some(match day {
        1 => say!("Monday"),
        2 => say!("Tuesday"),
        3 => say!("Wednesday"),
        4 => say!("Thursday"),
        5 => say!("Friday"),
        6 => say!("Saturday"),
        7 => say!("Sunday"),
        _ => return None,
    })
}

pub fn month(month: i8) -> String {
    match month {
        1 => say!("January"),
        2 => say!("February"),
        3 => say!("March"),
        4 => say!("April"),
        5 => say!("May"),
        6 => say!("June"),
        7 => say!("July"),
        8 => say!("August"),
        9 => say!("September"),
        10 => say!("October"),
        11 => say!("November"),
        _ => say!("December"),
    }
}

#[cfg(test)]
mod tests {
    use std::{fs, path::Path};

    #[test]
    fn a_value_never_becomes_a_blank_or_an_order() {
        let (site, page) = ("{page}".to_owned(), "{site} } {".to_owned());
        assert_eq!(say!("Open {page} on {site}?", site, page), "Open {site} } { on {page}?");
    }

    #[test]
    fn signs_that_are_no_blanks_stay() {
        assert_eq!(say!("From { to } or {}, {n}", n = 3), "From { to } or {}, 3");
    }

    #[test]
    fn one_and_several_are_whole_sentences() {
        let name = "Bali";
        let words = |n: usize| count!(n, "Grouped 1 tab as {name}", "Grouped {n} tabs as {name}", name);
        assert_eq!((words(1), words(0), words(12)), ("Grouped 1 tab as Bali".into(), "Grouped 0 tabs as Bali".into(), "Grouped 12 tabs as Bali".into()));
    }

    #[test]
    fn a_list_reads_like_one() {
        let list = |all: &[&str]| super::list(&all.iter().map(|s| s.to_string()).collect::<Vec<_>>());
        assert_eq!([list(&[]), list(&["a"]), list(&["a", "b"]), list(&["a", "b", "c"])], ["", "a", "a and b", "a, b and c"]);
    }

    /// The usual ways to tell the person something. A sentence in one of them without `say!` could not be translated.
    #[test]
    fn no_text_for_the_person_goes_around_this_file() {
        const WAYS: [&str; 8] = [
            "Problem::new(ProblemKind::Other, \"",
            "other(\"",
            "own_step(StepKind::Create, format!(",
            "ok_or(\"",
            "reason: \"",
            "reason: format!(",
            "title: \"",
            "title: format!(",
        ];
        fn look(folder: &Path, found: &mut Vec<String>) {
            for entry in fs::read_dir(folder).unwrap().flatten() {
                let path = entry.path();
                if path.is_dir() {
                    look(&path, found);
                    continue;
                }
                // tools.rs only speaks to an AI, and so does a sentence that begins with the name of an argument.
                if ["say.rs", "tests.rs", "tools.rs"].iter().any(|name| path.ends_with(name)) {
                    continue;
                }
                let text = fs::read_to_string(&path).unwrap();
                for (number, line) in text.split("#[cfg(test)]").next().unwrap().lines().enumerate() {
                    if WAYS.iter().any(|way| line.replace("(\"\\\"", "(").contains(way)) && !line.trim_start().starts_with("//") {
                        found.push(format!("{}:{}: {}", path.display(), number + 1, line.trim()));
                    }
                }
            }
        }
        let mut found = vec![];
        look(&Path::new(env!("CARGO_MANIFEST_DIR")).join("src"), &mut found);
        assert!(found.is_empty(), "\n{}", found.join("\n"));
    }
}
