//! The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
//! one scenario, every scenario proves an example that exists, in the spec of its own feature, and no feature has
//! scenarios while its spec still has open questions. And the layout holds: every test in the specs target is a
//! scenario carrying an example id, inside a feature module.
//!
//! A spec is `docs/specs/<feature>.md` with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: …" and
//! open questions as "- [ ] …" (answered: "- [x] … answer") under "## Open questions".
//! A feature is a module declared in the specs target's root ([`SCENARIO_ROOT`]): the module `order_cancellation`
//! (the folder `order_cancellation/`) belongs to `order-cancellation.md`. A scenario is a test function whose name starts
//! with the example id in snake case: `fn ord_1_when_cancelled_it_is_refunded_in_full()` proves ORD-1, and
//! `cargo test --test specs ord_1_` runs it.
//!
//! Copy this file next to the specs target's `main.rs` (declare it there: `mod specs_match_their_examples;`) and set
//! [`SPEC_FOLDER`] and [`SCENARIO_ROOT`]. Dev-dependency: `syn = { version = "3", features = ["full"] }`.
//! The repository root is `SPEC_REPOSITORY_ROOT` when set, else the nearest folder with `.git` above the package.

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

/// The spec folder, from the repository root.
const SPEC_FOLDER: &str = "docs/specs";

/// The specs target's root file, from this package's folder; the modules it declares are the features.
const SCENARIO_ROOT: &str = "tests/specs/main.rs";

/// This module: its own tests are not scenarios.
const THIS_MODULE: &str = "specs_match_their_examples";

#[test]
fn every_agreed_example_has_one_scenario_and_every_scenario_an_example() {
    let specs = read_specs();
    let scenarios: Vec<Scenario> = tests().into_iter().filter_map(|t| t.scenario()).collect();
    let mut problems = Vec::new();

    let mut by_id: BTreeMap<&str, Vec<&Scenario>> = BTreeMap::new();
    for s in &scenarios {
        by_id.entry(&s.id).or_default().push(s);
    }
    for (id, group) in &by_id {
        if group.len() > 1 {
            let names: Vec<&str> = group.iter().map(|s| s.name.as_str()).collect();
            problems.push(format!("{id} is proved by {} scenarios ({}): one example, one scenario", group.len(), names.join(", ")));
        }
        for s in group {
            match specs.iter().find(|spec| spec.examples.iter().any(|e| e == id)) {
                None => problems.push(format!("{} proves {id}, which no spec in {SPEC_FOLDER} holds", s.name)),
                Some(home) if home.name != s.feature => problems.push(format!(
                    "{} proves {id} from {}.md, but sits in the feature folder for {}.md",
                    s.name, home.name, s.feature
                )),
                Some(_) => {}
            }
        }
    }

    for spec in &specs {
        let built = scenarios.iter().any(|s| s.feature == spec.name);
        if !spec.open_questions.is_empty() && (spec.status == "Agreed" || built) {
            problems.push(format!(
                "{}.md has open questions ({}): answer them before it is agreed or built",
                spec.name,
                spec.open_questions.join("; ")
            ));
        }
        if spec.status != "Agreed" {
            continue;
        }
        for id in spec.examples.iter().filter(|id| !scenarios.iter().any(|s| &s.id == *id)) {
            problems.push(format!("{id} in {}.md has no scenario", spec.name));
        }
    }

    assert!(problems.is_empty(), "Specs and scenarios disagree:\n{}", problems.join("\n"));
}

#[test]
fn every_scenario_carries_an_example_id_and_sits_in_a_feature_folder() {
    let mut problems = Vec::new();
    for test in tests() {
        if test.module.is_empty() {
            problems.push(format!(
                "{} sits outside a feature folder: move it into the module of the feature whose example it proves",
                test.name()
            ));
        } else if example_id(&test.function).is_none() {
            problems.push(format!(
                "{} has no example id: start its name with the id of the example it proves, in snake case (ord_1_…)",
                test.name()
            ));
        }
    }
    assert!(problems.is_empty(), "Scenarios out of place:\n{}", problems.join("\n"));
}

struct Spec {
    name: String,
    status: String,
    examples: Vec<String>,
    open_questions: Vec<String>,
}

struct Test {
    module: Vec<String>,
    function: String,
}

struct Scenario {
    id: String,
    name: String,
    feature: String,
}

impl Test {
    fn name(&self) -> String {
        self.module.iter().chain([&self.function]).cloned().collect::<Vec<_>>().join("::")
    }

    fn scenario(&self) -> Option<Scenario> {
        let feature = self.module.first()?.replace('_', "-");
        Some(Scenario { id: example_id(&self.function)?, name: self.name(), feature })
    }
}

/// `ord_1_when_cancelled` proves ORD-1: letters (and digits) first, then the number.
fn example_id(function: &str) -> Option<String> {
    let mut parts = function.split('_');
    let prefix = parts.next()?;
    let number = parts.next()?;
    let prefix_ok = prefix.starts_with(|c: char| c.is_ascii_lowercase())
        && prefix.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit());
    let number_ok = !number.is_empty() && number.chars().all(|c| c.is_ascii_digit());
    (prefix_ok && number_ok).then(|| format!("{}-{number}", prefix.to_ascii_uppercase()))
}

fn read_specs() -> Vec<Spec> {
    let folder = repository_root().join(SPEC_FOLDER);
    // No spec folder means no specs to check, so an empty list is the right answer; any other failure to read it fails the
    // check instead of passing it with nothing read.
    let entries = match fs::read_dir(&folder) {
        Ok(entries) => entries,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Vec::new(),
        Err(e) => panic!("cannot read the spec folder {}: {e}", folder.display()),
    };
    let mut files: Vec<PathBuf> = entries.flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "md")).collect();
    files.sort();
    files
        .iter()
        .map(|file| {
            let text = fs::read_to_string(file).expect("a spec can be read");
            let open_questions = match text.find("## Open questions") {
                Some(at) => text[at..]
                    .lines()
                    .filter_map(|l| l.strip_prefix("- [ ] "))
                    .map(|q| q.trim().to_string())
                    .filter(|q| !q.is_empty())
                    .collect(),
                None => Vec::new(),
            };
            let status = text
                .lines()
                .find_map(|l| l.strip_prefix("Status:"))
                .and_then(|s| s.split(|c: char| !(c.is_alphanumeric() || c == '_')).find(|w| !w.is_empty()))
                .unwrap_or("Agreed")
                .to_string();
            let examples = text
                .lines()
                .filter_map(|l| l.strip_prefix("### Example "))
                .filter_map(|l| l.split_once(':').map(|(id, _)| id))
                .filter(|id| is_example_id(id))
                .map(str::to_string)
                .collect();
            Spec { name: file.file_stem().unwrap().to_string_lossy().into_owned(), status, examples, open_questions }
        })
        .collect()
}

/// `ORD-1`: an upper-case letter, upper-case letters or digits, a hyphen, digits.
fn is_example_id(id: &str) -> bool {
    let Some((prefix, number)) = id.split_once('-') else { return false };
    prefix.starts_with(|c: char| c.is_ascii_uppercase())
        && prefix.chars().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit())
        && !number.is_empty()
        && number.chars().all(|c| c.is_ascii_digit())
}

/// Every test function in the specs target, found by following its module declarations from [`SCENARIO_ROOT`].
fn tests() -> Vec<Test> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join(SCENARIO_ROOT);
    let folder = root.parent().unwrap().to_path_buf();
    let mut found = Vec::new();
    read_module_file(&root, &folder, &mut Vec::new(), &mut found);
    found
}

fn read_module_file(file: &Path, children: &Path, module: &mut Vec<String>, found: &mut Vec<Test>) {
    let text = fs::read_to_string(file).unwrap_or_else(|e| panic!("{} cannot be read: {e}", file.display()));
    let syntax = syn::parse_file(&text).unwrap_or_else(|e| panic!("{} cannot be parsed: {e}", file.display()));
    read_items(&syntax.items, children, module, found);
}

fn read_items(items: &[syn::Item], children: &Path, module: &mut Vec<String>, found: &mut Vec<Test>) {
    for item in items {
        match item {
            syn::Item::Fn(f) if f.attrs.iter().any(is_test_attribute) => {
                found.push(Test { module: module.clone(), function: f.sig.ident.to_string() });
            }
            syn::Item::Mod(m) => {
                let name = m.ident.to_string();
                if module.is_empty() && name == THIS_MODULE {
                    continue;
                }
                module.push(name.clone());
                let explicit = path_attribute(m).map(|p| children.join(p));
                match (&m.content, explicit) {
                    (Some((_, inner)), explicit) => {
                        let folder = explicit.unwrap_or_else(|| children.join(&name));
                        read_items(inner, &folder, module, found);
                    }
                    (None, Some(file)) => {
                        let folder = file.parent().unwrap().to_path_buf();
                        read_module_file(&file, &folder, module, found);
                    }
                    (None, None) => {
                        let flat = children.join(format!("{name}.rs"));
                        if flat.is_file() {
                            read_module_file(&flat, &children.join(&name), module, found);
                        } else {
                            let nested = children.join(&name).join("mod.rs");
                            read_module_file(&nested, &children.join(&name), module, found);
                        }
                    }
                }
                module.pop();
            }
            _ => {}
        }
    }
}

/// `#[test]`, `#[tokio::test]` and the like, `#[rstest]`, `#[test_case(…)]`.
fn is_test_attribute(attr: &syn::Attribute) -> bool {
    attr.path().segments.last().is_some_and(|s| s.ident == "test" || s.ident == "rstest" || s.ident == "test_case")
}

fn path_attribute(m: &syn::ItemMod) -> Option<String> {
    m.attrs.iter().find(|a| a.path().is_ident("path")).and_then(|a| match &a.meta {
        syn::Meta::NameValue(nv) => match &nv.value {
            syn::Expr::Lit(syn::ExprLit { lit: syn::Lit::Str(s), .. }) => Some(s.value()),
            _ => None,
        },
        _ => None,
    })
}

fn repository_root() -> PathBuf {
    if let Some(root) = std::env::var_os("SPEC_REPOSITORY_ROOT").filter(|r| !r.is_empty()) {
        return PathBuf::from(root);
    }
    let start = Path::new(env!("CARGO_MANIFEST_DIR"));
    start
        .ancestors()
        .find(|dir| dir.join(".git").exists())
        .unwrap_or_else(|| panic!("no repository root above {}; set SPEC_REPOSITORY_ROOT", start.display()))
        .to_path_buf()
}
