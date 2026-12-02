//! Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in
//! [`ADR_FOLDER`] and its status in any common form ("Status: Accepted", "**Status:** Accepted", a "## Status" heading,
//! a "| Status | Accepted |" table row, or "status:" in front matter); an ADR whose status cannot be read fails. For an accepted one, takes the lines under its
//! "## Enforced by", or, for an adopted ADR kept in its own format, under its file name in the register [`REGISTER`], of
//! the form ``- `kind`: `path` …``, and fails when there are none, a kind is unknown, a path does not exist, or a
//! `review-only` line gives no reason. Proposed and superseded decisions are not checked.
//! Copy this file to `tests/adrs_are_enforced.rs` of one package and set [`ADR_FOLDER`]. It needs no dependencies.
//! The repository root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder with `.git` above the package.

use std::fs;
use std::path::{Path, PathBuf};

/// The ADR folder, from the repository root.
const ADR_FOLDER: &str = "docs/adr";

/// The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines.
const REGISTER: &str = "enforced-by.md";

const KINDS: [&str; 5] = ["compile", "analyzer", "architecture-test", "behaviour-test", "review-only"];

#[test]
fn every_accepted_decision_names_an_enforcement_that_exists() {
    let root = repository_root();
    let folder = root.join(ADR_FOLDER);
    assert!(folder.is_dir(), "no ADR folder at {ADR_FOLDER}: set ADR_FOLDER at the top of this test");

    let mut adrs: Vec<PathBuf> = fs::read_dir(&folder)
        .expect("the ADR folder can be read")
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|x| x == "md"))
        .collect();
    adrs.sort();

    let register = fs::read_to_string(folder.join(REGISTER)).unwrap_or_default();
    let mut problems = Vec::new();
    for adr in adrs {
        let name = adr.file_name().unwrap().to_string_lossy().into_owned();
        let lower = name.to_lowercase();
        if name == REGISTER || lower == "readme.md" || lower.starts_with("template") {
            continue;
        }
        let text = fs::read_to_string(&adr).expect("an ADR can be read");
        let Some(status) = status_of(&text) else {
            problems.push(format!("{name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)"));
            continue;
        };
        if !status.starts_with("accepted") {
            continue;
        }
        let mut lines = section(&text, "Enforced by");
        if lines.is_empty() {
            lines = section(&register, &name);
        }
        if lines.is_empty() {
            problems.push(format!("{name}: accepted, but no line under '## Enforced by'"));
            continue;
        }
        for line in lines {
            let Some((kind, rest)) = parse_line(&line) else {
                problems.push(format!("{name}: '{line}' is not '- `kind`: `path` …'"));
                continue;
            };
            if !KINDS.contains(&kind) {
                problems.push(format!("{name}: unknown kind '{kind}' (one of {})", KINDS.join(", ")));
                continue;
            }
            if kind == "review-only" {
                if rest.chars().count() < 20 || rest.to_lowercase().contains("not yet enforced") {
                    problems.push(format!(
                        "{name}: review-only needs the reason no check can decide it and what a reviewer looks for"
                    ));
                }
                continue;
            }
            let Some(path) = first_path(rest) else {
                problems.push(format!("{name}: '{kind}' names no file or setting in backticks"));
                continue;
            };
            let file = path.split([':', '#']).next().unwrap_or(path);
            if !root.join(file).exists() {
                problems.push(format!("{name}: '{kind}' names {file}, which does not exist"));
            }
        }
    }

    assert!(problems.is_empty(), "Decisions without a working enforcement:\n{}", problems.join("\n"));
}

/// The status in any common form, lower-cased, or `None` when none can be read.
fn status_of(text: &str) -> Option<String> {
    let lines: Vec<&str> = text.lines().collect();
    // Status: X, **Status:** X, **Status**: X (the value may follow on a later line)
    for (i, line) in lines.iter().enumerate() {
        let rest = strip_stars(line);
        let Some(head) = rest.get(..6).filter(|h| h.eq_ignore_ascii_case("status")) else { continue };
        let rest = &rest[head.len()..];
        if rest.starts_with(|c: char| c.is_ascii_alphanumeric()) {
            continue;
        }
        let rest = rest.strip_prefix(':').unwrap_or(rest);
        let rest = strip_stars(rest);
        let rest = rest.strip_prefix(':').unwrap_or(rest);
        let after: Vec<&str> = std::iter::once(rest).chain(lines[i + 1..].iter().copied()).collect();
        let value = after.iter().map(|l| l.trim()).find(|l| !l.is_empty());
        if let Some(word) = value.and_then(|v| word(strip_stars(v))) {
            return Some(word);
        }
    }
    // ## Status (or ###), then the value on the next non-empty line
    for (i, line) in lines.iter().enumerate() {
        let hashes = line.chars().take_while(|c| *c == '#').count();
        if (2..=3).contains(&hashes) && line[hashes..].trim().eq_ignore_ascii_case("status") {
            let value = lines[i + 1..].iter().map(|l| l.trim()).find(|l| !l.is_empty());
            return value.and_then(|v| word(strip_stars(v)));
        }
    }
    // a table row: | **Status** | Accepted |
    for line in &lines {
        let Some(cells) = line.strip_prefix('|') else { continue };
        let mut cells = cells.split('|');
        let (Some(key), Some(value)) = (cells.next(), cells.next()) else { continue };
        if !strip_stars(key.trim()).trim_end_matches('*').eq_ignore_ascii_case("status") {
            continue;
        }
        if let Some(word) = word(strip_stars(value.trim_start())) {
            return Some(word);
        }
    }
    // status: in front matter
    if lines.first().is_some_and(|l| l.trim_end() == "---") {
        for line in lines[1..].iter().take_while(|l| l.trim_end() != "---") {
            if line.get(..7).is_some_and(|h| h.eq_ignore_ascii_case("status:")) {
                return word(line[7..].trim_start().trim_start_matches('"'));
            }
        }
    }
    None
}

fn strip_stars(s: &str) -> &str {
    let s = s.strip_prefix('*').unwrap_or(s);
    s.strip_prefix('*').unwrap_or(s)
}

/// The leading letters, lower-cased.
fn word(s: &str) -> Option<String> {
    let w: String = s.chars().take_while(|c| c.is_ascii_alphabetic()).collect();
    (!w.is_empty()).then(|| w.to_lowercase())
}

/// The lines starting with "- " between the heading "## <heading>" and the next "## " heading.
fn section(text: &str, heading: &str) -> Vec<String> {
    let mut lines = text.lines().map(str::trim_end);
    let wanted = format!("## {heading}");
    if !lines.any(|l| l == wanted) {
        return Vec::new();
    }
    lines.take_while(|l| !l.starts_with("## ")).filter(|l| l.starts_with("- ")).map(str::to_string).collect()
}

/// ``- `kind`: rest`` into (kind, rest), the kind being lower-case letters and hyphens.
fn parse_line(line: &str) -> Option<(&str, &str)> {
    let after = line.strip_prefix("- `")?;
    let (kind, rest) = after.split_once('`')?;
    if kind.is_empty() || !kind.chars().all(|c| c.is_ascii_lowercase() || c == '-') {
        return None;
    }
    Some((kind, rest.strip_prefix(':')?.trim()))
}

/// The text in the first pair of backticks at the start of `rest`.
fn first_path(rest: &str) -> Option<&str> {
    let (path, _) = rest.strip_prefix('`')?.split_once('`')?;
    (!path.is_empty()).then_some(path)
}

fn repository_root() -> PathBuf {
    if let Some(root) = std::env::var_os("ADR_REPOSITORY_ROOT").filter(|r| !r.is_empty()) {
        return PathBuf::from(root);
    }
    let start = Path::new(env!("CARGO_MANIFEST_DIR"));
    start
        .ancestors()
        .find(|dir| dir.join(".git").exists())
        .unwrap_or_else(|| panic!("no repository root above {}; set ADR_REPOSITORY_ROOT", start.display()))
        .to_path_buf()
}
